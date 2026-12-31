import assert from "node:assert/strict";
import { readdirSync, readFileSync } from "node:fs";
import { test } from "node:test";
import { decode } from "fast-png";
import { bindings, format, samples, template } from "../preview/data.js";
import { devices, preview, render, sizes, source } from "../preview/index.js";
import { layout } from "../preview/layout.js";
import { reference } from "./reference.js";
import { inferKind } from "../queries.js";

const read = (path: string) => JSON.parse(readFileSync(path, "utf8"));
const weather = read("../../docs/fixtures/weather-legacy.json");
const steps = read("../../docs/examples/steps.miniapp.json");

test("preview renders each requested family to a 2x PNG, including medium fallback for large", () => {
  const { previews, issues } = preview({ manifest: steps, families: Object.keys(sizes) });
  assert.deepEqual(issues, []);
  assert.equal(previews.length, 7);
  for (const { family, image, findings } of previews) {
    const [w, h] = sizes[family];
    assert.equal(image.type, "image");
    assert.equal(image.mimeType, "image/png");
    const png = decode(Buffer.from(image.data, "base64"));
    assert.deepEqual([png.width, png.height], [w * 2, h * 2]);
    assert.ok(findings.some(f => f.rule === "sf-symbol-approximate" && f.severity === "info"));
  }
});

test("provider logos validate and draw in their brand colors", () => {
  const logo = (name: string, main?: string) => ({ type: "icon", name, size: 32, ...(main ? { colors: { main } } : {}) });
  const manifest = { ...reference, widgets: { systemSmall: { type: "vstack", spacing: 8, children: [
    { type: "hstack", spacing: 8, children: [
      logo("brand.claude", "#D97757"), logo("brand.deepseek", "#4D6BFE"), logo("brand.gemini", "#4285F4"),
    ] },
    { type: "hstack", spacing: 8, children: [
      logo("brand.anthropic"), logo("brand.grok"), logo("brand.openai"),
    ] },
  ] } } };
  const { previews, issues } = preview({ manifest, families: ["systemSmall"] });
  assert.deepEqual(issues, []);
  const [{ image, findings }] = previews;
  assert.deepEqual(findings.map(f => f.rule), []);
  const png = decode(Buffer.from(image.data, "base64"));
  const near = ([r, g, b]: number[], hex: string) => [1, 3, 5].every((i, k) => Math.abs([r, g, b][k] - parseInt(hex.slice(i, i + 2), 16)) < 8);
  const count = (hex: string) => {
    let n = 0;
    for (let i = 0; i < png.data.length; i += png.channels) if (near([png.data[i], png.data[i + 1], png.data[i + 2]], hex)) n++;
    return n;
  };
  assert.ok(count("#D97757") > 600, "claude");
  assert.ok(count("#4D6BFE") > 600, "deepseek");
  assert.ok(count("#4285F4") > 600, "gemini");
  assert.ok(count("#FFFFFF") > 1200, "monochrome brand marks");
  for (const name of ["brand.claude", "brand.cursor", "brand.gemini", "brand.grok", "brand.openai"]) {
    const shown = widget({ type: "icon", name, size: 40, matchSymbol: true });
    assert.deepEqual(rules(shown), [], name);
  }
});

test("preview accepts packages and reports invalid inputs before rendering", () => {
  const { id, ...manifest } = weather;
  const files = [{ path: "orbit.json", content: JSON.stringify({ package: { formatVersion: 1 }, manifest }) }];
  const families = ["systemSmall"];
  assert.deepEqual(preview({ files, families }), preview({ manifest: weather, families }));
  assert.deepEqual(preview({ files, families: null }), preview({ files }));
  for (const input of [{}, { files: [] }, { files, manifest }, { manifest }, { files, now: "invalid" },
    { files, data: { x: {} } }, { files, families: ["constructor"] }, { files, families: "systemSmall" }, { files, families: [1] }]) {
    const result = preview(input);
    assert.ok(result.issues.length);
    assert.deepEqual(result.previews, []);
  }
  const screenOnly = { ...manifest, formatVersion: 1, layout: { type: "text", text: "Hallo" }, widgets: {} };
  const noWidgets = [{ path: "orbit.json", content: JSON.stringify({ package: { formatVersion: 1 }, manifest: screenOnly }) }];
  assert.deepEqual(preview({ files: noWidgets }).issues.map(i => i.path), ["manifest.widgets"]);
  assert.deepEqual(preview({ manifest: { ...screenOnly, id: "screen" } }).issues.map(i => i.path), ["widgets"]);
  assert.deepEqual(preview({ files, families: [] }).issues.map(i => i.path), ["families"]);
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

test("texts in neighbouring columns need a 2 pt gap", () => {
  const row = (spacing: number) => ({ type: "hstack", spacing, children: [{ type: "text", text: "14", size: 13 }, { type: "text", text: "15", size: 13 }] });
  assert.ok(rules(widget(row(1))).includes("text-crowded"));
  assert.ok(!rules(widget(row(2))).includes("text-crowded"));
  const texts = (spacing: number, ...parts: string[]) => ({ type: "hstack", spacing, children: parts.map(text => ({ type: "text", text, size: 13 })) });
  assert.ok(!rules(widget(texts(1, "14", "{=''}"))).includes("text-crowded"));
  assert.ok(rules(widget(texts(0.5, "14", "{=''}", "15"))).includes("text-crowded"));
  assert.ok(rules(widget(texts(0, "H: 11°", "T: 3°"))).includes("text-crowded"));
  assert.ok(rules(widget(texts(0, "14", "15"))).includes("text-crowded"));
  const spaced = { type: "hstack", spacing: 0, children: [
    { type: "text", text: "14", size: 13 }, { type: "spacer", minLength: 1, layoutPriority: -1, frame: { width: 1 } }, { type: "text", text: "°15", size: 13 },
  ] };
  assert.ok(rules(widget(spaced)).includes("text-crowded"));
  const dates = { type: "repeat", count: 7, spacing: 0, item: { type: "text", text: "{=14 + index}°", size: 13 } };
  const datesCrowded = render({ ...reference, widgets: { systemSmall: dates } } as never, "systemSmall", samples(), "standard").findings
    .filter(f => f.rule === "text-crowded");
  assert.equal(datesCrowded.length, 6);
  const strip = (size: number) => ({ type: "repeat", count: 7, spacing: 0, item: { type: "vstack", spacing: 1, frame: { maxWidth: "infinity" }, children: [
    { type: "text", text: "{=weekdayName(index + 1, 'narrow')}", size: 11, weight: "semibold" },
    { type: "text", text: "{=14 + index}", size, weight: "semibold", design: "rounded", monospacedDigit: true },
  ] } });
  const crowded = render({ ...reference, widgets: { systemSmall: strip(12) } } as never, "systemSmall", samples(), "standard").findings
    .filter(f => f.rule === "text-crowded");
  assert.equal(crowded.length, 6);
  assert.ok(crowded.every(f => Number(f.gap) < 2 && String(f.sibling).includes(".item[")));
  assert.ok(!rules(widget(strip(9))).includes("text-crowded"));
  assert.ok(!rules(widget({ type: "vstack", spacing: 0, children: [{ type: "text", text: "14", size: 13 }, { type: "text", text: "15", size: 13 }] })).includes("text-crowded"));
});

test("weather glyph ink that leaves its square with matchSymbol counts for sibling overlap", () => {
  const row = (spacing: number, matchSymbol = true) => ({ type: "hstack", spacing, children: [
    { type: "icon", name: "{weather.hour1.icon}", fallback: "weather.cloud", size: 17, matchSymbol }, { type: "text", text: "Rain", size: 13 },
  ] });
  const draw = (systemSmall: object) => rules(render({ ...reference, widgets: { systemSmall } } as never, "systemSmall",
    samples({}, { "weather.hour1.icon": "weather.partly-day" })));
  assert.ok(draw(row(0)).includes("sibling-overlap"));
  assert.ok(!draw(row(4)).includes("sibling-overlap"));
  assert.ok(!draw(row(0, false)).includes("sibling-overlap"));
  assert.ok(!rules(widget({ ...row(0), children: [{ type: "icon", name: "drop", size: 17 }, { type: "text", text: "Rain", size: 13 }] })).includes("sibling-overlap"));
  const speaker = (weight: string) => rules(widget({ type: "hstack", spacing: 0, children: [
    { type: "icon", name: "speaker-simple-x", weight, size: 64 }, { type: "text", text: "Mute", size: 13 },
  ] }));
  assert.ok(!speaker("regular").includes("sibling-overlap"));
  assert.ok(!speaker("fill").includes("sibling-overlap"));
  assert.ok(speaker("bold").includes("sibling-overlap"));
  const edge = (matchSymbol?: boolean) => rules(render({ ...reference, widgets: { accessoryRectangular: { type: "hstack", children: [
    { type: "icon", name: "weather.partly-day", size: 15, matchSymbol }, { type: "spacer" },
  ] } } } as never, "accessoryRectangular", samples()));
  assert.ok(edge(true).includes("widget-overflow"));
  assert.ok(!edge().includes("widget-overflow"));
  const raised = rules(render({ ...reference, widgets: { accessoryRectangular: {
    type: "icon", name: "weather.cloud", size: 40, offset: { y: -20 },
  } } } as never, "accessoryRectangular", samples()));
  assert.ok(!raised.includes("widget-overflow"));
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
  const started = process.cpuUsage();
  const deep = preview({ manifest: { ...reference, widgets: { systemSmall: node } } });
  assert.match(deep.issues[0].message, /deeper than 12/);
  const wide = preview({ manifest: { ...reference, widgets: { systemSmall: { type: "vstack", children: Array.from({ length: 500 }, () => ({ type: "spacer" })) } } } });
  assert.match(wide.issues[0].message, /more than 400/);
  const { user, system } = process.cpuUsage(started);
  assert.ok(user + system < 1e6, `${(user + system) / 1000} ms CPU`);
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
  assert.deepEqual(at("en-US"), ["Wednesday", "12/16/2026", "4:25\u202fPM", "6,843", "7 hr, 32 min", "68%", "2.61 mi", "10", "49 °F"]);
  assert.match(preview({ manifest: weather, locale: "no such locale!" }).issues[0].path, /locale/);
});

test("numbers round ties to even like Foundation, weather temperatures half up, AM/PM after a narrow space", () => {
  const data = samples({}, { "weather.temperature": 2.5 }, "2026-12-16T15:25:00Z", "en-US");
  assert.deepEqual([format(data, 2.5, "number"), format(data, 3.5, "number"), format(data, 0.685, "percent"),
    format(data, 1.25, "decimal"), format(data, 0.125, "plain"), format(data, "weather.temperature", "number")],
  ["2", "4", "68%", "1.2", "0.125", "3"]);
  assert.equal(format(data, "date.now"), "12/16/2026, 4:25\u202fPM");
});

test("a valid tree near the limits previews every family quickly", () => {
  const branch = (depth: number): object => depth === 0 ? { type: "text", text: "Hi there", size: 11, lineLimit: 1 }
    : { type: depth % 2 ? "hstack" : "vstack", children: [branch(depth - 1), { type: "spacer" }, branch(depth - 1)] };
  const tree = branch(7);
  // CPU time of this process, so parallel test files on a busy runner do not count; an exponential layout
  // would take minutes. This tree takes 1.5 to 2.3 s warm and up to 3.9 s on a cold first run at load 20.
  const started = process.cpuUsage();
  const result = preview({ manifest: { ...reference, widgets: Object.fromEntries(Object.keys(sizes).map(f => [f, tree])) } });
  const { user, system } = process.cpuUsage(started);
  assert.deepEqual(result.issues, []);
  assert.equal(result.previews.length, 7);
  assert.ok(user + system < 5e6, `${(user + system) / 1000} ms CPU`);
});

test("a tapToggle widget previews its initial view, and the other one with the flag in data", () => {
  const manifest = read("../../docs/fixtures/manifests/v2-tap-toggle.json");
  const shown = (data?: Record<string, number>) => {
    const { issues, previews } = preview({ manifest, data });
    assert.deepEqual(issues, []);
    assert.deepEqual(previews.map(p => p.family), ["systemSmall"]);
    return previews[0].image;
  };
  assert.deepEqual(shown({ "state.goal": 0 }), shown());
  assert.notDeepEqual(shown({ "state.goal": 1 }), shown());
});

test("undeclared families fall back like MiniAppWidgets.layout(for:): extra large portrait to large to medium to small, the rest to a placeholder", () => {
  const text = (t: string) => ({ type: "text", text: t });
  const app = (widgets: object) => ({ tint: "blue", name: "Probe", symbol: "ruler", widgets });
  const used = (widgets: object, family: keyof typeof sizes) => {
    const { path, node } = source(app(widgets), family, samples());
    return path + ":" + (node.type === "text" ? node.text : node.children!.map(c => c.type).join("+"));
  };
  assert.equal(used({ systemSmall: text("s") }, "systemLarge"), "widgets.systemSmall:s");
  assert.equal(used({ systemSmall: text("s") }, "systemMedium"), "widgets.systemSmall:s");
  assert.equal(used({ systemSmall: text("s"), systemMedium: text("m") }, "systemLarge"), "widgets.systemMedium:m");
  assert.equal(used({ systemSmall: text("s"), systemLarge: text("l") }, "systemExtraLargePortrait"), "widgets.systemLarge:l");
  assert.equal(used({ systemMedium: text("m") }, "systemExtraLargePortrait"), "widgets.systemMedium:m");
  // Nothing falls back to a larger family or from a Home Screen family to the Lock Screen.
  assert.equal(used({ systemLarge: text("l") }, "systemSmall"), "widgets.systemSmall:symbol+text");
  assert.equal(used({ systemLarge: text("l") }, "systemMedium"), "widgets.systemMedium:symbol+text");
  assert.equal(used({ systemExtraLargePortrait: text("x") }, "systemLarge"), "widgets.systemLarge:symbol+text");
  assert.equal(used({ systemSmall: text("s") }, "accessoryCircular"), "widgets.accessoryCircular:symbol");
  assert.equal(used({ systemSmall: text("s") }, "accessoryRectangular"), "widgets.accessoryRectangular:symbol");
  assert.equal(used({ systemSmall: text("s") }, "accessoryInline"), "widgets.accessoryInline:symbol+text");
});

// Device numbers below come from a widget render at 3x for test/probes/metrics.miniapp.json.
const probe = read("test/probes/metrics.miniapp.json");
function inkRows(png: ReturnType<typeof decode>, [x0, x1, y0, y1]: number[]) {
  const rows: number[] = [];
  for (let y = y0 * 2; y < y1 * 2; y++) for (let x = x0 * 2; x < x1 * 2; x++) {
    const i = (y * png.width + x) * png.channels;
    if (png.data[i] + png.data[i + 1] + png.data[i + 2] > 450) { rows.push(y / 2); break; }
  }
  return [rows[0], rows.at(-1)! + 0.5];
}
const layoutOf = (node: object, [w, h]: number[]) => layout(node as Parameters<typeof layout>[0], "w", samples(), { w: w - 32, h: h - 32 });

test("minScale shrinks text to the proposed height like SwiftUI, and a shrunk hero is reported", () => {
  const [small] = preview({ manifest: probe, families: ["systemSmall"] }).previews;
  const png = decode(Buffer.from(small.image.data, "base64"));
  // The 48 pt countdown gets 39 pt of height in the stack and draws at about 34 pt, as on the device.
  for (const [rect, device] of [[[20, 45, 60, 115], [84, 108.33]], [[55, 100, 95, 115], [100.67, 111.33]],
    [[20, 100, 116, 132], [119.33, 130.67]], [[20, 100, 133, 150], [137.33, 146.67]]]) {
    inkRows(png, rect).forEach((row, i) => assert.ok(Math.abs(row - device[i]) <= 1, `${rect}: ${row} vs ${device[i]}`));
  }
  const scaled = small.findings.find(f => f.rule === "text-scaled")!;
  assert.equal(scaled.severity, "warning");
  assert.ok(Math.abs(Number(scaled.size) - 33.8) < 0.5 && scaled.requested === 48);
  // Short frames: 40 pt in 30 pt of height, 20 pt at minScale 0.9 in 10 pt (unreachable: minimum scale),
  // 20 pt at minScale 0.8 in 20 pt. Device digit heights: 18.33, 12.67 and 12 pt.
  const root = layoutOf(probe.widgets.systemMedium, sizes.systemMedium);
  const size = (i: number) => root.children[i].children[0].text!.font.size;
  assert.deepEqual([size(0), size(1), size(2)].map(n => Math.round(n * 10) / 10), [25.1, 18, 16.8]);
});

test("text frames use SF Pro's line height rounded up to device pixels", () => {
  const root = layoutOf(probe.widgets.systemLarge, sizes.systemLarge);
  // Measured background bands of 11, 13, 15, 17, 20, 22, 28, 34 and 48 pt rows on the device.
  const device = [13.33, 15.67, 18, 20.33, 24, 26.33, 33.67, 40.67, 57.33];
  root.children.forEach((row, i) => assert.ok(Math.abs(row.h - device[i]) < 0.01, `${row.h} vs ${device[i]}`));
});

test("Lock Screen contrast uses the vibrant rendering, where pure red on black is a dark gray", () => {
  const red = { type: "text", text: "Alarm", size: 15, color: "#FF0000" };
  const app = { ...reference, widgets: { accessoryRectangular: red, systemSmall: red } } as never;
  const lock = render(app, "accessoryRectangular", samples()).findings.find(f => f.rule === "low-contrast");
  assert.ok(lock && Math.abs(Number(lock.ratio) - 1.74) < 0.05, JSON.stringify(lock));
  assert.ok(!render(app, "systemSmall", samples()).findings.some(f => f.rule === "low-contrast"));
});

test("overflow and overlap use the painted bounds of gauges and circles", () => {
  const gauge = { type: "gauge", value: 1, goal: 2, text: "1", frame: { width: 70, height: 70 }, offset: { x: 68 } };
  assert.ok(rules(widget(gauge)).includes("widget-overflow"));
  // A circle draws as a 10 pt dot centered in its 90 pt frame; the label overlaps only the empty frame.
  const dot = { type: "shape", shape: "circle", frame: { width: 90, height: 10 } };
  const label = { type: "text", text: "Label", size: 13, offset: { x: -35 } };
  assert.ok(!rules(widget({ type: "hstack", spacing: 0, children: [dot, label] })).includes("sibling-overlap"));
  assert.ok(rules(widget({ type: "hstack", spacing: 0, children: [dot, { ...label, offset: { x: -45 } }] })).includes("sibling-overlap"));
});

test("rows compare nested marks across columns, and a circle overlaps only where it is drawn", () => {
  const column = (dy: number) => ({ type: "vstack", children: [{ type: "text", text: "A", size: 13 },
    { type: "zstack", frame: { height: 24 }, children: [{ type: "icon", name: "star", size: 12, offset: { y: dy } }] }] });
  const shifted = widget({ type: "hstack", children: [column(0), column(6), column(0)] });
  assert.deepEqual(shifted.findings.filter(f => f.rule === "misaligned-row").map(f => f.path),
    ["widgets.systemSmall.children[1].children[1].children[0]"]);
  assert.ok(!rules(widget({ type: "hstack", children: [column(0), column(0), column(0)] })).includes("misaligned-row"));
  // An 80×12 circle draws a 12 pt dot ending at x 46; the square after it starts at 60.
  const gap = widget({ type: "hstack", spacing: 0, children: [{ type: "shape", shape: "circle", frame: { width: 80, height: 12 } },
    { type: "shape", shape: "rectangle", frame: { width: 12, height: 12 }, offset: { x: -20 } }] });
  assert.ok(!rules(gap).includes("sibling-overlap"));
});

test("content that a later opaque ZStack layer covers is reported as hidden", () => {
  const text = { type: "text", text: "Hello", size: 15 };
  const cover = { type: "shape", shape: "rectangle", fill: "#000000" };
  assert.deepEqual(widget({ type: "zstack", children: [text, cover] }).findings.filter(f => f.rule === "hidden-content").map(f => f.path),
    ["widgets.systemSmall.children[0]"]);
  assert.ok(!rules(widget({ type: "zstack", children: [cover, text] })).includes("hidden-content"));
  assert.ok(!rules(widget({ type: "zstack", children: [text, { ...cover, opacity: 0.5 }] })).includes("hidden-content"));
});

test("a gauge draws the system's 58 pt capacity ring, centered like on the device", () => {
  const app = { ...reference, widgets: { accessoryCircular: { type: "gauge", value: 1, goal: 2, symbol: "figure.walk" } } } as never;
  const png = decode(Buffer.from(render(app, "accessoryCircular", samples()).image.data, "base64"));
  const lit: number[] = [];
  const y = png.height / 2;
  for (let x = 0; x < png.width; x++) {
    const i = (y * png.width + x) * png.channels;
    if (png.data[i] + png.data[i + 1] + png.data[i + 2] > 40) lit.push(x / 2);
  }
  // Device ring: 9 to 67 pt across the middle row of the 76 pt widget.
  assert.ok(Math.abs(lit[0] - 9) <= 1 && Math.abs(lit.at(-1)! + 0.5 - 67) <= 1, `${lit[0]} – ${lit.at(-1)}`);
});

test("device standard previews the 6.1-inch widget sizes", () => {
  const families = ["systemSmall", "systemMedium", "accessoryCircular", "accessoryRectangular"];
  const { previews, issues } = preview({ manifest: steps, families, device: "standard" });
  assert.deepEqual(issues, []);
  assert.deepEqual(previews.map(p => [p.width, p.height]), [[158, 158], [338, 158], [72, 72], [160, 72]]);
  assert.deepEqual(previews.map(p => { const png = decode(Buffer.from(p.image.data, "base64")); return png.width; }), [316, 676, 144, 320]);
  assert.equal(preview({ manifest: steps, device: "huge" }).issues[0].path, "device");
});

test("extra large portrait follows SpringBoard's 4 × 6 grid on each device, the Duo's widgets 334 pt wide", () => {
  const families = ["systemSmall", "systemMedium", "systemLarge", "systemExtraLargePortrait"];
  const canvases = (device: string) => preview({ manifest: steps, families, device }).previews.map(p => [p.width, p.height]);
  assert.deepEqual(canvases("max"), [[170, 170], [364, 170], [364, 382], [364, 594]]);
  assert.deepEqual(canvases("standard"), [[158, 158], [338, 158], [338, 354], [338, 550]]);
  assert.deepEqual(canvases("duo"), [[158, 158], [334, 158], [334, 354], [334, 550]]);
  // Six rows of cells are the large widget plus its height less one small widget.
  for (const canvas of Object.values(devices)) {
    assert.equal(canvas.systemExtraLargePortrait[1], 2 * canvas.systemLarge[1] - canvas.systemSmall[1]);
  }
});

test("digits and separators take SF Pro's advances in the Text and Display cuts", () => {
  // Band widths measured on the device for test/probes/digits (13 pt ×10) and display-digits (28 pt ×4).
  const rows = (file: string, family: keyof typeof sizes) => {
    const app = read("test/probes/" + file + ".miniapp.json");
    return layoutOf(app.widgets[family], sizes[family]).children.map(column => column.children.map(row => row.w));
  };
  const text = rows("digits", "systemLarge"), display = rows("display-digits", "systemLarge");
  const close = (actual: number, device: number) => assert.ok(Math.abs(actual - device) <= 0.34, `${actual} vs ${device}`);
  close(text[0][1], 59.67); close(text[1][10], 42.33); close(text[2][13], 87.33); close(text[1][8], 87);
  close(display[0][1], 51.33); close(display[1][7], 64.67); close(display[2][6], 71.67);
});

test("huge numbers preview without failing: whole numbers to 2^53 as data, any duration as a literal or state", () => {
  const app = { ...reference, dataBindings: ["health.steps.today"], state: { big: { kind: "number", initial: 1e20 } },
    widgets: { systemSmall: { type: "vstack", children: [{ type: "number", value: 1e20, format: "duration", size: 13 },
      { type: "text", text: "{state.big:duration} {health.steps.today:number}", size: 13 }] } } };
  const result = preview({ manifest: app as never, data: { "health.steps.today": 2 ** 53 }, families: ["systemSmall"] });
  assert.deepEqual(result.issues, []);
  assert.equal(result.previews.length, 1);
  assert.match(template(samples(app.state as never, {}, undefined, "en-US"), "{state.big:duration}"), /^27,777,777,777,777,\d{3} hr, \d+ min$/);
});

test("a partial image stays a warning in front of capped findings", () => {
  const layers = [...Array.from({ length: 40 }, () => ({ type: "symbol", name: "star" })),
    ...Array.from({ length: 25 }, () => ({ type: "shape", shape: "rectangle", fill: "#0A84FF", opacity: 0.9 })),
    { type: "shape", shape: "rectangle", fill: "#FF0000", opacity: 0.99 }];
  const [first] = widget({ type: "zstack", children: [...layers, ...Array.from({ length: 60 }, () => ({ type: "text", text: "x".repeat(400), size: 9 }))] }).findings;
  assert.deepEqual([first.rule, first.severity], ["draw-budget", "warning"]);
  const labels = { type: "vstack", children: Array.from({ length: 60 }, () => ({ type: "text", text: "x".repeat(400), size: 9 })) };
  const capped = widget(labels).findings;
  assert.deepEqual([capped[0].rule, capped[0].severity, capped.length], ["more-findings", "warning", 41]);
  assert.ok(capped.every(f => [f.text, f.rendered].every(v => v === undefined || String(v).length <= 121)));
  let deep: object = { type: "text", text: "x".repeat(400), size: 13, lineLimit: 1 };
  for (let i = 0; i < 11; i++) deep = { type: "vstack", children: [{ type: "spacer" }, deep] };
  const [truncated] = widget(deep).findings.filter(f => f.rule === "text-truncated");
  assert.equal(truncated.path, "widgets.systemSmall" + ".children[1]".repeat(11));
});

test("a switch on a state key reads 12.4 as Swift does in the de-DE locale, not 12,4", () => {
  const label = { type: "text", text: "", lineLimit: 1 };
  const node = { type: "switch", value: "state.level", default: { ...label, text: "default" },
    cases: { "12.4": { ...label, text: "dot" }, "12,4": { ...label, text: "comma" } } };
  const picked = (data: object) => layout(node as never, "root", data as never, { w: 100, h: 50 }).children[0].text?.text;
  const state = { level: { kind: "number", initial: 12.4 } };
  assert.equal(picked(samples(state as never, {}, undefined, "de-DE")), "dot");
  assert.equal(picked(samples(state as never, { "state.level": 12.4 }, undefined, "de-DE")), "dot");
  assert.equal(template(samples(state as never, {}, undefined, "de-DE"), "{state.level}"), "12,4");
});

test("repeat items count toward the findings cap and the draw budget", () => {
  const cell = { type: "zstack", children: Array.from({ length: 30 }, () => ({ type: "shape", shape: "rectangle", fill: "#0A84FF", opacity: 0.9 })) };
  const label = { type: "text", text: "{=index} " + "x".repeat(200), size: 9 };
  const findings = widget({ type: "zstack", children: [{ type: "repeat", count: 60, spacing: 0, item: cell }, { type: "repeat", count: 60, spacing: 0, item: label }] }).findings;
  assert.deepEqual(findings.slice(0, 2).map(f => `${f.rule} ${f.severity}`), ["draw-budget warning", "more-findings warning"]);
  assert.ok(findings.length <= 42);
});

test("the examples preview without findings on both canvases, apart from inline text at xxxLarge", () => {
  const dir = "../../docs/examples/";
  for (const file of readdirSync(dir).filter(name => name.endsWith(".json"))) {
    const manifest = JSON.parse(readFileSync(dir + file, "utf8"));
    // Before, on and after Christmas Eve, and in January, so the advent and calendar states are all drawn.
    for (const now of ["2026-12-16T16:05:00+01:00", "2026-12-24T09:00:00+01:00", "2026-12-25T09:00:00+01:00", "2027-01-10T09:00:00+01:00"]) {
      for (const device of ["max", "standard"]) {
        for (const { family, findings } of preview({ manifest, device, now }).previews) {
          const left = findings.filter(f => f.rule !== "sf-symbol-approximate");
          assert.deepEqual(left, [], `${file} ${now} ${device} ${family}`);
        }
      }
    }
  }
});

const names = ["Garmisch-Partenkirchen", "Elternabend der Klasse 4b in der Aula", "Jahresgespräch mit der Abteilungsleitung",
  "Weihnachtsfeier des Sportvereins", "Gemeindezentrum Elmsted, Großer Saal", "Verwaltungsgebäude, Raum 3.142",
  "Vereinsheim am Sportplatz", "Maximiliane Hohenberger-Schulz", "Konstantin von Wartenberg", "Anna-Katharina Lindqvist"];
const long: Record<string, string | number> = {
  "location.place": names[0], "weather.condition": "Schneeschauer", "weather.temperature": -12, "weather.high": -8, "weather.low": -15,
  ...Object.fromEntries([1, 2, 3, 4, 5, 6].map(n => [`weather.hour${n}.temperature`, -11 - n])),
  "calendar.next.title": names[1], "calendar.next2.title": names[2], "calendar.next3.title": names[3],
  "calendar.next.location": names[4], "calendar.next2.location": names[5], "calendar.next3.location": names[6],
  "calendar.today.count": 12, "calendar.today.remaining": 11, "calendar.tomorrow.count": 10, "reminders.open.count": 23,
  "contacts.birthdays.count": 12, "contacts.birthdays.next.name": names[7], "contacts.birthdays.next.days": 28,
  "contacts.birthdays.next2.name": names[8], "contacts.birthdays.next2.days": 29, "contacts.birthdays.next3.name": names[9], "contacts.birthdays.next3.days": 30,
  "health.steps.today": 23456, "health.steps.goal": 12000, "health.steps.progress": 1.9547, "health.dietaryWater.today": 12500,
  "health.sleep.asleep": 38700, "health.sleep.inBed": 40500, "health.sleep.deep": 7000, "health.sleep.asleepAvg7d": 37900,
};
const examples = readdirSync("../../docs/examples/").filter(name => name.endsWith(".json"))
  .map(file => ({ file, manifest: read("../../docs/examples/" + file) }));

test("the examples pass the long-value preview on both canvases", () => {
  for (const { file, manifest } of examples) {
    for (const device of ["max", "standard"]) {
      for (const { family, findings } of preview({ manifest, device, data: long, now: "2026-12-16T16:05:00+01:00" }).previews) {
        const left = findings.filter(f => f.rule !== "sf-symbol-approximate"
          && !(f.rule === "text-scaled" && (f.severity === "info" || Number(f.requested) >= 28))
          && !(f.rule === "text-truncated" && names.some(name => String(f.text).includes(name))));
        assert.deepEqual(left, [], `${file} ${device} ${family}`);
      }
    }
  }
});

const glyphs = ["clear-day", "clear-night", "partly-day", "partly-night", "cloud", "fog", "drizzle", "rain", "snow", "storm", "sunrise", "sunset"];
const glyphKeys = ["weather.icon", ...[1, 2, 3, 4, 5, 6].map(n => `weather.hour${n}.icon`)];

test("the examples pass the long-value preview with every weather glyph, as the skill asks", () => {
  for (const { file, manifest } of examples.filter(({ manifest }) => manifest.dataBindings.some((key: string) => glyphKeys.includes(key)))) {
    for (const glyph of glyphs) {
      const data = { ...long, ...Object.fromEntries(glyphKeys.map(key => [key, `weather.${glyph}`])) };
      for (const device of ["max", "standard"]) {
        for (const { family, findings } of preview({ manifest, device, data, now: "2026-12-16T16:05:00+01:00" }).previews) {
          const left = findings.filter(f => f.rule !== "sf-symbol-approximate"
            && !(f.rule === "text-scaled" && (f.severity === "info" || Number(f.requested) >= 28))
            && !(f.rule === "text-truncated" && names.some(name => String(f.text).includes(name))));
          assert.deepEqual(left, [], `${file} ${glyph} ${device} ${family}`);
        }
      }
    }
  }
  const skill = readFileSync("skills/orbit-app/SKILL.md", "utf8");
  for (const glyph of glyphs) assert.ok(skill.includes("`" + glyph + "`") || skill.includes("`weather." + glyph + "`"), glyph);
});

function shownTexts(manifest: Parameters<typeof source>[0], family: keyof typeof sizes, data: object, now: string, device: keyof typeof devices) {
  const values = samples(undefined, data as never, now);
  const { path, node } = source(manifest, family, values);
  const [w, h] = devices[device][family];
  const texts: string[] = [];
  const walk = (box: ReturnType<typeof layout>) => {
    if (box.node.opacity === 0) return;
    if (box.text) texts.push(box.text.text);
    box.children.forEach(walk);
  };
  walk(layout(node, path, values, { w, h }));
  return texts;
}
const missingValue = (text: string) =>
  [...text.matchAll(/–/g)].some(m => !(/\d\s*$/.test(text.slice(0, m.index)) && /^\s*\d/.test(text.slice(m.index + 1))));

test("the examples preview without findings or a missing-value dash when their data is missing", () => {
  const now = "2026-12-16T16:05:00+01:00";
  for (const { file, manifest } of examples) {
    const data = Object.fromEntries(manifest.dataBindings.map((key: string) => [key, null]));
    for (const device of ["max", "standard"] as const) {
      for (const { family, findings } of preview({ manifest, device, data, now }).previews) {
        assert.deepEqual(findings.filter(f => f.rule !== "sf-symbol-approximate"), [], `${file} ${device} ${family}`);
        const texts = shownTexts(manifest, family, data, now, device)
          .filter(text => !(family === "accessoryCircular" && /^–[°%]?$/.test(text)));
        assert.deepEqual(texts.filter(missingValue), [], `${file} ${device} ${family}`);
      }
    }
  }
  assert.ok(missingValue("in – Tagen") && missingValue("–° –") && !missingValue("16:30 – 17:00"));
});

test("an inline line of 19 characters fits beside its symbol at xxxLarge and 20 do not, as the skill states", () => {
  const cut = (text: string, device: string) => preview({ device, manifest: {
    formatVersion: 2, id: "inline", name: "Inline", symbol: "star", tint: "#CBA6F7", version: 1, dataBindings: [],
    widgets: { accessoryInline: { type: "hstack", children: [{ type: "symbol", name: "calendar" }, { type: "text", text }] } },
  } }).previews[0].findings.some(f => f.rule === "text-truncated");
  for (const device of ["max", "standard"]) {
    assert.equal(cut("abcdefghijklmnopqrs", device), false, device);
    assert.equal(cut("-12° Schneeschauer", device), false, device);
    assert.equal(cut("abcdefghijklmnopqrst", device), true, device);
  }
  assert.match(readFileSync("skills/orbit-app/SKILL.md", "utf8"), /`accessoryInline` \| one line, at most 19 characters/);
});

test("revision 2.5: queries get sample rows up to their limit, and data overrides them", () => {
  const queries = { shifts: { source: "calendar", limit: 3, titleStartsWith: ["Früh", "Spät", "S3P"] }, events: { source: "calendar" } };
  const data = samples({}, { "query.shifts.2.title": "Nacht" }, "2026-12-18T09:00:00+01:00", "de-DE", queries);
  assert.equal(data["query.shifts.count"], 3);
  assert.equal(data["query.events.count"], 8);
  assert.equal(data["query.shifts.4.title"], undefined);
  assert.equal(template(data, "{query.shifts.1.matched} {query.shifts.2.title} {query.shifts.2.matched}"), "Früh Nacht Spät");
  assert.equal(template(data, "{=item('shifts', 1, 'start'):time} {=daysUntil(item('shifts', 3, 'start'))}"), "07:00 1");
  assert.equal(template(data, "{query.events.1.title}"), "Team-Meeting");
  const manifest = read("../../docs/fixtures/manifests/v2-queries-calendar.json");
  const { issues, previews } = preview({ manifest });
  assert.deepEqual(issues, []);
  assert.equal(previews.length, 1);
});

test("revision 2.5: health, workouts and sleep queries get plausible sample rows in the field's display", () => {
  const queries = {
    steps: { source: "health", type: "stepCount", bucket: "day" },
    heart: { source: "health", type: "heartRate", aggregate: "max", days: 7 },
    runs: { source: "workouts", activity: "running", limit: 2 },
    sleep: { source: "sleep", nights: 3 },
  };
  const data = samples({}, {}, "2026-12-18T09:00:00+01:00", "de-DE", queries);
  assert.equal(data["query.steps.count"], 7);
  assert.equal(data["query.steps.7.date"], "2026-12-18T00:00:00.000Z");
  assert.equal(data["query.steps.value"], [1, 2, 3, 4, 5, 6, 7].reduce((sum, slot) => sum + (data[`query.steps.${slot}.value`] as number), 0));
  assert.equal(data["query.heart.count"], 1);
  assert.equal(data["query.heart.value"], data["query.heart.1.value"]);
  assert.deepEqual([data["query.runs.1.type"], data["query.runs.2.type"]], ["Running", "Running"]);
  assert.equal(data["query.sleep.count"], 3);
  assert.match(template(data, "{query.runs.1.distance:unit}"), /^\d+,\d+\s+km$/);
  assert.match(template(data, "{query.sleep.3.asleep:unit}"), /^\d+ Std\., \d+ Min\.$/);
});

test("revision 2.5: reminders and birthdays queries get sample rows of their own fields", () => {
  const queries = {
    todo: { source: "reminders", limit: 3, lists: ["Einkauf"] },
    done: { source: "reminders", completed: "only", limit: 2, titleStartsWith: ["Müll", "Altglas"] },
    people: { source: "birthdays", limit: 2 },
  };
  const data = samples({}, {}, "2026-12-18T09:00:00+01:00", "de-DE", queries);
  assert.equal(data["query.todo.count"], 3);
  assert.equal(data["query.todo.1.list"], "Einkauf");
  assert.equal(data["query.todo.1.overdue"], 1);
  assert.equal(template(data, "{=item('todo', 1, 'days')} {=item('todo', 2, 'days')} {query.todo.2.due:time}"), "-1 0 10:00");
  assert.equal(data["query.done.1.completed"], 1);
  assert.match(template(data, "{=reminderURL(item('todo', 2, 'id'))}"), /^x-apple-reminderkit:\/\/REMCDReminder\/[0-9-]+$/);
  assert.notEqual(data["query.todo.1.id"], data["query.todo.2.id"]);
  assert.equal(template(data, "{=item('todo', 1, 'location')}"), "Marktplatz 5");
  assert.equal(data["query.todo.2.location"], undefined);
  assert.equal(data["query.done.1.due"], undefined);
  assert.equal(template(data, "{query.done.1.matched} {query.done.2.matched}"), "Müll Altglas");
  assert.equal(data["query.todo.1.matched"], undefined);
  assert.equal(template(data, "{query.people.2.name} {=item('people', 2, 'days')} {query.people.1.age}"), "Jonas Keller 3 34");
  const { issues, previews } = preview({ manifest: read("../../docs/fixtures/manifests/v2-queries-reminders-birthdays.json") });
  assert.deepEqual(issues, []);
  assert.equal(previews.length, 1);
});

test("revision 2.5: executor queries get sample rows from their fields or from data, and ISO dates read as dates", () => {
  const queries = {
    mails: { source: "executor", path: "tools.orbit-mail.important", rows: "messages", fields: { subject: "subject" }, limit: 2 },
    weather: { source: "executor", path: "tools.weather.now", limit: 5 },
  };
  const data = samples({}, { "query.weather.1.at": "2026-12-18T07:30:00Z", "query.weather.2.summary": "Regen" }, "2026-12-18T09:00:00+01:00", "de-DE", queries);
  assert.equal(data["query.mails.count"], 2);
  assert.equal(data["query.mails.2.subject"], "subject 2");
  assert.equal(data["query.weather.count"], 2);
  assert.equal(template(data, "{query.weather.1.at:time} {query.weather.2.summary} {query.mails.updated:time}"), "08:30 Regen 09:00");
  const { issues, previews } = preview({ manifest: read("../../docs/fixtures/manifests/v2-queries-executor.json") });
  assert.deepEqual(issues, []);
  assert.equal(previews.length, 1);
});

test("executor query texts read as dates only in the form docs/fixtures/executor-dates.json shares with the phone", () => {
  const { cases } = read("../../docs/fixtures/executor-dates.json") as { cases: { text: string; date: string | null }[] };
  for (const { text, date } of cases) assert.equal(inferKind(text), date === null ? "text" : "date", text);
  for (const { text, date } of cases) if (date !== null) assert.equal(new Date(text).toISOString(), date, text);
});
