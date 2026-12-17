import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { test } from "node:test";
import { evaluate, parse, type Value } from "../expression.js";
import { samples, template } from "../preview/data.js";
import { preview } from "../preview/index.js";
import { layout, type Box, type Node } from "../preview/layout.js";
import { validateManifest } from "../validate.js";

const advent = JSON.parse(readFileSync("../../docs/examples/advent-countdown.miniapp.json", "utf8"));
const widget = (node: unknown, dataBindings = ["health.steps.today"]) => ({
  formatVersion: 2, id: "w", name: "W", symbol: "calendar", tint: "blue", version: 1, dataBindings, widgets: { systemSmall: node },
});
const issues = (node: unknown) => validateManifest(widget(node)).map(({ path, message }) => `${path}: ${message}`);
const texts = (box: Box): string[] => [...(box.text ? [box.text.lines.join(" ")] : []), ...box.children.flatMap(texts)];

test("the advent example validates and previews without findings, with the doors computed from the date", () => {
  assert.deepEqual(validateManifest(advent), []);
  for (const device of ["max", "standard"]) {
    for (const { findings } of preview({ manifest: advent, families: ["systemSmall", "systemMedium"], now: "2026-12-16T16:05:00+01:00", device }).previews) {
      assert.deepEqual(findings, []);
    }
  }
  const data = samples({}, {}, "2026-12-16T16:05:00+01:00");
  const medium = layout(advent.widgets.systemMedium, "widgets.systemMedium", data, { w: 332, h: 138 });
  const grid = medium.children[1];
  assert.equal(grid.children.length, 4);
  assert.deepEqual(grid.children.map((row) => row.children.length), [6, 6, 6, 6]);
  const door = (index: number) => grid.children[Math.floor(index / 6)].children[index % 6];
  assert.equal(door(15).path, "widgets.systemMedium.children[1].item[15]");
  const look = (box: Box) => [box.children[0].node.fill, box.children[0].node.stroke, box.children[1].node.color].join(" ");
  assert.deepEqual([0, 14, 15, 16, 23].map((index) => look(door(index))), [
    "#CBA6F7 #CBA6F7 #1E1E2E", "#CBA6F7 #CBA6F7 #1E1E2E", "#313244 #CDD6F4 #CDD6F4", "#313244 #313244 #A6ADC8", "#F38BA8 #F38BA8 #1E1E2E",
  ]);
  assert.ok(texts(medium).includes("8") && texts(medium).includes("Do, 24. Dezember"));
  const eve = layout(advent.widgets.systemMedium, "m", samples({}, {}, "2026-12-24T09:00:00+01:00"), { w: 332, h: 138 });
  assert.equal(look(eve.children[1].children[3].children[5]), "#313244 #CDD6F4 #CDD6F4");
  assert.ok(texts(eve).includes("Heute!"));
  const after = layout(advent.widgets.systemMedium, "m", samples({}, {}, "2026-12-27T09:00:00+01:00"), { w: 332, h: 138 });
  assert.ok(after.children[1].children.every((row) => row.children.every((cell) => look(cell) === "#CBA6F7 #CBA6F7 #1E1E2E")));
  assert.deepEqual(texts(after.children[0]), ["Weihnachten", "Frohes Fest", "So, 27. Dezember"]);
});

test("a computed color takes its value when that is a color, else the default", () => {
  const data = samples({}, {}, "2026-12-16T16:05:00+01:00");
  const node = (color: string): Node => ({ type: "text", text: "x", color });
  assert.equal(layout(node("=weekday() == 3 ? '#cba6f7' : 'red'"), "r", data, { w: 50, h: 50 }).node.color, "#CBA6F7");
  assert.equal(layout(node("=weekday() == 3 ? 'mauve' : 'red'"), "r", data, { w: 50, h: 50 }).node.color, undefined);
  assert.equal(layout({ type: "vstack", background: "=1", children: [] }, "r", data, { w: 50, h: 50 }).node.background, undefined);
  assert.deepEqual(issues({ type: "text", text: "x", color: "=weekday() == 7 ? 'mauve' : 1" }), [
    "widgets.systemSmall.color: must compute a color name or #RRGGBB, not number",
    'widgets.systemSmall.color: "mauve" is not a color; use a name such as red or #RRGGBB',
  ]);
  assert.deepEqual(issues({ type: "text", text: "x", color: "=day() > 1 ? '#+12345' : 'red'" }), [
    'widgets.systemSmall.color: "#+12345" is not a color; use a name such as red or #RRGGBB',
  ]);
  assert.deepEqual(issues({ type: "repeat", count: 2, item: { type: "text", text: "x", when: "=has('index')" } }), []);
  assert.deepEqual(issues({ type: "text", text: "x", when: "=has('index')" }), ["widgets.systemSmall.when: index is only defined inside a repeat item"]);
  assert.deepEqual(issues({ type: "shape", shape: "circle", fill: "=day() > 3", stroke: "=state.x" }), [
    "widgets.systemSmall.fill: must compute a color name or #RRGGBB, not true or false",
    'widgets.systemSmall.stroke: "state.x" is not declared in state',
  ]);
  assert.deepEqual(issues({ type: "symbol", name: "star", colors: ["=red"] }).length, 1);
});

test("when hides a component like an absent one, and a grid keeps every cell's place", () => {
  const data = samples({}, {}, "2026-12-16T16:05:00+01:00");
  const label = (text: string, when?: string): Node => ({ type: "text", text, size: 12, lineLimit: 1, fixedSize: true, when });
  const row = layout({ type: "hstack", spacing: 10, children: [label("A"), label("B", "=false"), label("C", "weekday() == 3")] }, "root", data, { w: 200, h: 50 });
  assert.deepEqual(texts(row), ["A", "C"]);
  assert.equal(row.children[1].path, "root.children[2]");
  const grid = layout({ type: "repeat", count: "=weekday()", columns: 2, spacing: 4, item: label("{=index}", "=index != 1") }, "root", data, { w: 200, h: 100 });
  assert.deepEqual(grid.children.map((r) => r.children.map((cell) => cell.node.opacity ?? 1)), [[1, 0], [1, 0]]);
  assert.deepEqual(texts(grid), ["0", "1", "2", "3"]);
  assert.equal(template(data, "KW {=week()} · {=today():date} · {=1 > 2 ? 'ja' : 'nein'}"), "KW 51 · 16.12.2026 · nein");
});

test("validator reports expression problems like the app", () => {
  assert.deepEqual(issues({ type: "text", text: "x", when: "=index > 2" }), ["widgets.systemSmall.when: index is only defined inside a repeat item"]);
  assert.deepEqual(issues({ type: "number", value: "=weather.temperature + 1" }), [
    'widgets.systemSmall.value: "weather.temperature" is missing from dataBindings',
  ]);
  assert.deepEqual(issues({ type: "progress", value: "=weekdayName(1)", goal: 7 }), ["widgets.systemSmall.value: must compute a number, not text"]);
  assert.deepEqual(issues({ type: "text", text: "{=day(health.steps.today)} {=format(now, 'fancy')}" }), [
    "widgets.systemSmall.text: day() argument 1 must be a date, not a number",
    'widgets.systemSmall.text: unknown format "fancy"; use one of plain, number, decimal, percent, time, date, weekday, duration, unit',
  ]);
  assert.deepEqual(issues({ type: "switch", value: "=1 = 2", cases: { a: { type: "divider" } } }), [
    "widgets.systemSmall.value: invalid expression: use == to compare",
  ]);
  assert.deepEqual(issues({ type: "text", text: "{=1 +}" }), ['widgets.systemSmall.text: invalid template: invalid expression: unexpected "}"']);
  assert.deepEqual(issues({ type: "repeat", count: 2.5, columns: 0, item: { type: "text", text: "{=index}" } }), [
    "widgets.systemSmall.count: must be a whole number from 1 to 60, or an expression",
    "widgets.systemSmall.columns: must be 1 to 60",
  ]);
  assert.deepEqual(issues({ type: "repeat", count: 3, item: { type: "text", text: "x", when: "=index > health.steps.today" } }), []);
  const item = { type: "zstack", children: Array.from({ length: 6 }, () => ({ type: "divider" })) };
  assert.deepEqual(issues({ type: "repeat", count: 57, item }), []);
  assert.deepEqual(issues({ type: "repeat", count: "=day()", item }), ["widgets.systemSmall: has more than 400 components"]);
});

test("a very long template expression stops at the length limit", () => {
  const started = Date.now();
  assert.deepEqual(issues({ type: "text", text: "{=" + "1+".repeat(100_000) + "1}" }), [
    "widgets.systemSmall.text: invalid template: invalid expression: longer than 500 characters",
  ]);
  assert.deepEqual(issues({ type: "text", text: "{=" + "1+".repeat(249) + "1}" }), [
    "widgets.systemSmall.text: invalid template: invalid expression: nests deeper than 32 levels",
  ]);
  assert.ok(Date.now() - started < 2000);
});

test("a grid's hidden cells and rows count toward the size limits", () => {
  const grid = (item: unknown) => ({ type: "repeat", count: 1, columns: 8, item });
  assert.deepEqual(issues(grid(grid(grid({ type: "text", text: "x" })))), ["widgets.systemSmall: has more than 400 components"]);
  assert.deepEqual(issues(grid(grid({ type: "text", text: "x" }))), []);
  const data = samples({}, {}, "2026-12-16T16:05:00+01:00");
  const cells = (box: Box): number => (box.node.type === "text" ? 1 : 0) + box.children.reduce((sum, child) => sum + cells(child), 0);
  assert.equal(cells(layout(grid(grid({ type: "text", text: "x" })) as Node, "root", data, { w: 300, h: 300 })), 64);
});

test("a switch on a data key matches its raw value, a computed value its plain text", () => {
  const manifest = {
    ...widget({ type: "switch", value: "weather.temperature", cases: { "12": { type: "text", text: "twelve" }, "12.4": { type: "text", text: "raw" } }, default: { type: "text", text: "other" } }, ["weather.temperature"]),
  };
  const data = samples({}, { "weather.temperature": 12.4 }, "2026-12-16T16:05:00+01:00");
  assert.deepEqual(texts(layout(manifest.widgets.systemSmall as Node, "root", data, { w: 100, h: 100 })), ["raw"]);
  const computed = { type: "switch", value: "=weather.temperature", cases: { "12.4": { type: "text", text: "exact" } } };
  assert.deepEqual(texts(layout(computed as Node, "root", data, { w: 100, h: 100 })), ["exact"]);
});

test("names of Object.prototype are unknown functions and keys, never exceptions", () => {
  assert.deepEqual(issues({ type: "text", text: "x", when: "=constructor()" }), ['widgets.systemSmall.when: invalid expression: unknown function "constructor"']);
  assert.deepEqual(issues({ type: "text", text: "{=@}" }), ['widgets.systemSmall.text: invalid template: invalid expression: unexpected character "@"']);
  assert.deepEqual(issues({ type: "text", text: "{=toString}", when: "=state.constructor" }), [
    'widgets.systemSmall.when: "state.constructor" is not declared in state',
    'widgets.systemSmall.text: unknown data key "toString"; see "Data keys" in the orbit-app skill',
  ]);
  const data = samples({}, {}, "2026-12-16T16:05:00+01:00");
  assert.equal(template(data, "{=constructor ?? 'none'}"), "none");
});

test("a repeat count is a whole number or an expression, never a bare data key", () => {
  assert.deepEqual(issues({ type: "repeat", count: "health.steps.today", item: { type: "divider" } }), [
    "widgets.systemSmall.count: must be a whole number from 1 to 60, or an expression",
  ]);
  assert.deepEqual(issues({ type: "repeat", count: "=health.steps.today", item: { type: "divider" } }), []);
});

test("the Kalenderblatt example shows this week from Monday with today on a pill and Sunday in red", () => {
  const kalender = JSON.parse(readFileSync("../../docs/examples/kalenderblatt.miniapp.json", "utf8"));
  assert.deepEqual(validateManifest(kalender), []);
  for (const device of ["max", "standard"]) {
    for (const { findings } of preview({ manifest: kalender, families: ["systemSmall", "systemMedium", "accessoryRectangular"], now: "2026-12-16T16:05:00+01:00", device }).previews) {
      assert.deepEqual(findings, []);
    }
  }
  const medium = layout(kalender.widgets.systemMedium, "m", samples({}, {}, "2027-01-01T10:00:00+01:00"), { w: 332, h: 138 });
  const strip = medium.children[2].children[1].children[0];
  assert.deepEqual(strip.children.map((cell) => texts(cell).join(" ")), ["Mo 28", "Di 29", "Mi 30", "Do 31", "Fr 1", "Sa 2", "So 3"]);
  assert.deepEqual(strip.children.map((cell) => `${cell.node.background} ${cell.node.color}`).filter((_, i) => [3, 4, 6].includes(i)), [
    "#1E1E2E #CDD6F4", "#CBA6F7 #1E1E2E", "#1E1E2E #F38BA8",
  ]);
  assert.deepEqual(texts(medium.children[0]), ["Januar 2027", "KW 53"]);
});

test("the Kalenderblatt's month grid starts on the Monday before the 1st and mutes the neighbouring months", () => {
  const kalender = JSON.parse(readFileSync("../../docs/examples/kalenderblatt.miniapp.json", "utf8"));
  const large = layout(kalender.widgets.systemLarge, "l", samples({}, {}, "2027-01-01T10:00:00+01:00"), { w: 332, h: 350 });
  const cells = large.children[2].children.flatMap((row) => row.children);
  assert.equal(cells.length, 42);
  assert.deepEqual(cells.slice(0, 7).map((cell) => texts(cell).join(" ")), ["28", "29", "30", "31", "1", "2", "3"]);
  assert.deepEqual(texts(cells[41]), ["7"]);
  const color = (i: number) => cells[i].children.at(-1)!.node.color;
  assert.deepEqual([0, 3, 4, 5, 6, 41].map(color), ["#7F849C", "#7F849C", "#1E1E2E", "#CDD6F4", "#F38BA8", "#7F849C"]);
  assert.deepEqual(cells.map((cell, i) => cell.children.length === 2 ? i : -1).filter((i) => i >= 0), [4]);
});

test("a switch draws missing when its value has no data, and default as before without one", () => {
  const choice = (extra: object): Node => ({
    type: "switch", value: "health.steps.today", cases: { "0": { type: "text", text: "zero" } }, default: { type: "text", text: "other" }, ...extra,
  } as Node);
  const none = samples({}, { "health.steps.today": null }, "2026-12-16T16:05:00+01:00");
  const zero = samples({}, { "health.steps.today": 0 }, "2026-12-16T16:05:00+01:00");
  const missing = { missing: { type: "text", text: "no data" } };
  const draw = (node: Node, data: typeof none) => texts(layout(node, "r", data, { w: 100, h: 100 }));
  assert.deepEqual(draw(choice(missing), none), ["no data"]);
  assert.deepEqual(draw(choice(missing), zero), ["zero"]);
  assert.deepEqual(draw(choice({}), none), ["other"]);
  assert.equal(layout(choice(missing), "r", none, { w: 100, h: 100 }).children[0].path, "r.missing");
  assert.deepEqual(draw(choice({ value: "=health.steps.today / 0", ...missing }), zero), ["no data"]);
  assert.equal(template(none, "{=has('health.steps.today') ? 'ja' : 'nein'}"), "nein");
  assert.equal(template(zero, "{=has('health.steps.today') ? 'ja' : 'nein'}"), "ja");
});

test("huge repeat numbers are rejected and never overflow the preview", () => {
  const item = { type: "text", text: "x" };
  assert.deepEqual(issues({ type: "repeat", count: 3, columns: Number.MAX_SAFE_INTEGER, item }), ["widgets.systemSmall.columns: must be 1 to 60"]);
  assert.deepEqual(issues({ type: "repeat", count: 1e300, columns: 6, item }), ["widgets.systemSmall.count: must be a whole number from 1 to 60, or an expression"]);
  const data = samples({}, {}, "2026-12-16T16:05:00+01:00");
  const grid = layout({ type: "repeat", count: "=day()", columns: 1e300, item } as Node, "r", data, { w: 300, h: 300 });
  assert.equal(grid.children[0].children.length, 60);
});

test("a deep chain of missing components validates and previews in linear time", () => {
  let node: Record<string, unknown> = { type: "divider" };
  for (let depth = 0; depth < 20; depth++) node = { type: "switch", value: "health.steps.today", cases: { "0": { type: "divider" } }, missing: node };
  const started = performance.now();
  issues(node);
  layout(node as Node, "r", samples({}, { "health.steps.today": null }, "2026-12-16T16:05:00+01:00"), { w: 100, h: 100 });
  assert.ok(performance.now() - started < 2000, `${performance.now() - started} ms`);
});

test("every branch of a condition must fit its field, also inside arithmetic", () => {
  assert.deepEqual(issues({ type: "number", value: "=(day() > 0 ? 'bad' : false) + 0" }), ["widgets.systemSmall.value: must compute a number, not text"]);
  assert.deepEqual(issues({ type: "number", value: "=(day() > 0 ? 1 : 'x') * 2" }), ["widgets.systemSmall.value: * needs numbers, not text and a number"]);
  assert.deepEqual(issues({ type: "number", value: "=-(day() > 0 ? 'bad' : 1)" }), ["widgets.systemSmall.value: - needs a number, not text"]);
  assert.deepEqual(issues({ type: "number", value: "=abs(day() > 0 ? 'bad' : 1)" }), ["widgets.systemSmall.value: abs() argument 1 must be a number, not text"]);
  for (const text of ["{='a' + (day() > 0 ? 1 : 'x')}", "{=(day() > 15 ? 'Since ' : 15) + (day() > 15 ? today() : ' days')}",
    "{=-(day() > 0 ? 'bad' : 1)}", "{=abs(day() > 0 ? 'bad' : 1)}"]) {
    assert.deepEqual(issues({ type: "text", text }), [], text);
  }
});

test("format() reads a nested ?? once per key, not once per path", () => {
  let reads = 0;
  const env = { value: () => (reads++, 20), now: 0, timeZone: "UTC", locale: "en-US", format: (value: Value) => String(value) };
  let source = "health.steps.today";
  for (let i = 0; i < 15; i++) source = `format(${source} ?? 0, 'unit')`;
  assert.equal(evaluate(parse("=" + source), env), "20");
  assert.equal(reads, 1);
});
