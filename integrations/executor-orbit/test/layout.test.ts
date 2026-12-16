import assert from "node:assert/strict";
import { test } from "node:test";
import { layout, type Node } from "../preview/layout.js";
import { width } from "../preview/font.js";

const measure = (node: Node, w = 100, h = 50) => layout(node, "root", {}, { w, h });
const label = { type: "text", size: 12, text: "AB", lineLimit: 1 };
const spacer = { type: "spacer", minLength: 0 };
const ideal = width({ size: 12, weight: "regular" }, label.text);

test("two spacers share the remainder after fixed text and gaps", () => {
  const fixed = { ...label, fixedSize: "horizontal" as const };
  const row = measure({ type: "hstack", spacing: 2, children: [fixed, spacer, spacer, fixed] });
  const gap = (100 - 2 * ideal - 6) / 2;
  assert.deepEqual(row.children.map(child => child.w), [ideal, gap, gap, ideal]);
  assert.equal(row.children.at(-1)?.x, 100 - ideal);
  assert.equal(measure(fixed, 5).w, ideal);
});

test("infinite frame accepts horizontal proposal and aligns padded content at trailing edge", () => {
  const box = measure({ ...label, padding: 3, frame: { maxWidth: "infinity", alignment: "trailing" } });
  assert.equal(box.w, 100);
  // A 12 pt SF line is 14.32 pt, rounded up to 3x pixels.
  assert.ok(Math.abs(box.h - (43 / 3 + 6)) < 1e-9);
  assert.equal(box.content.x, 100 - ideal - 3);
  assert.equal(measure({ ...label, expand: "vertical" }).w, ideal);
  assert.equal(measure({ ...label, expand: "vertical" }).h, 50);
});

test("scale stops at minScale and truncates when the proposal is smaller", () => {
  const text = { ...label, minScale: 0.7 };
  assert.equal(measure(text, ideal * 0.75).text?.scale, 0.75);
  const clipped = measure(text, ideal / 2);
  assert.equal(clipped.text?.scale, 0.7);
  assert.equal(clipped.text?.truncated, true);
});

test("higher priority text gets space first and leaves a fixed sibling its minimum", () => {
  const row = measure({ type: "hstack", spacing: 0, children: [
    label, { ...label, layoutPriority: 1 }, { type: "shape", frame: { width: 10 } },
  ] }, ideal * 1.5 + 10);
  assert.deepEqual(row.children.map(box => box.w), [ideal / 2, ideal, 10]);
});

test("the flexible frame aligns a fixed frame around the centered expanded view", () => {
  const box = measure({ ...label, expand: "horizontal", frame: { width: 40, maxWidth: "infinity", alignment: "trailing" } });
  assert.equal(box.w, 100);
  assert.equal(box.content.x, 60 + (40 - ideal) / 2);
});

test("vertical fixedSize preserves wrapped height while horizontal fixedSize requests a single line", () => {
  const text = { ...label, text: "AB AB", lineLimit: 2 };
  assert.deepEqual(measure({ ...text, fixedSize: "vertical" }, ideal, 10).text?.lines, ["AB", "AB"]);
  assert.deepEqual(measure({ ...text, fixedSize: "horizontal" }, ideal, 10).text?.lines, ["AB AB"]);
});

test("minScale counts the extra lines that smaller type fits into the height", () => {
  const text = { type: "text", size: 10, minScale: 0.8, text: "word word word" };
  const wide = width({ size: 10, weight: "regular" }, "word word");
  const box = measure(text, wide * 0.85, 26);
  assert.ok(box.text!.scale < 1 && box.text!.scale >= 0.8);
  assert.equal(box.text!.truncated, false);
  assert.equal(box.text!.lines.length, 2);
});

test("only the highest layout priority sizes a ZStack", () => {
  const box = measure({ type: "zstack", children: [
    { type: "shape", frame: { width: 120, height: 120 } },
    { type: "shape", frame: { width: 20, height: 20 }, layoutPriority: 1 },
  ] }, 300, 300);
  assert.deepEqual([box.w, box.h], [20, 20]);
});

test("a fixedSize child wider than maxWidth overflows a frame capped at maxWidth", () => {
  const box = measure({ ...label, text: "ABABABABAB", fixedSize: true, frame: { maxWidth: 20 } }, 100);
  assert.equal(box.w, 20);
  assert.ok(box.content.w > 20);
});

test("Dynamic Type grows large styles less than small ones", () => {
  const at = (style: string, category: "large" | "xxxLarge") =>
    layout({ type: "text", style, text: "A" }, "root", {}, { w: 500, h: 500 }, category).text!.font.size;
  assert.equal(at("caption2", "xxxLarge") / at("caption2", "large"), 17 / 11);
  assert.equal(at("largeTitle", "xxxLarge") / at("largeTitle", "large"), 40 / 34);
  assert.equal(layout({ type: "text", size: 13, text: "A" }, "root", {}, { w: 500, h: 500 }, "xxxLarge").text!.font.size, 13);
});

test("a switch matches Swift's raw value text: plain number description and ISO 8601 date", () => {
  const pick = (data: Record<string, string | number>, value: string, key: string) => layout({
    type: "switch", value, cases: { [key]: { ...label, text: "case" } }, default: { ...label, text: "default" },
  }, "root", data, { w: 100, h: 50 }).children[0].text?.text;
  assert.equal(pick({ "weather.temperature": 9.5, "@locale": "de-DE" }, "weather.temperature", "9.5"), "case");
  assert.equal(pick({ "weather.temperature": 9 }, "weather.temperature", "9"), "case");
  assert.equal(pick({ "calendar.next.start": "2026-12-16T16:30:00+01:00" }, "calendar.next.start", "2026-12-16T15:30:00Z"), "case");
  assert.equal(pick({ "health.steps.today": 0.00001 }, "health.steps.today", "1e-05"), "case");
  // Whole numbers up to 2^53 either way read as digits, like #139's MiniAppNode.Switch.
  for (const [value, key] of [[2 ** 53, "9007199254740992"], [-(2 ** 53), "-9007199254740992"], [-0, "0"],
    [1e15, "1000000000000000"], [2 ** 53 + 2, "9.007199254740994e+15"], [1e16, "1e+16"]] as const) {
    assert.equal(pick({ "state.n": value }, "state.n", key), "case", key);
  }
});

test("the selected switch case's layoutPriority reaches the stack unless the switch sets its own", () => {
  const long = { type: "text", size: 12, text: "A long label that wants room", lineLimit: 1 };
  const row = (second: Node) => measure({ type: "hstack", spacing: 0, children: [long, second] }, 160);
  const plain = { ...long, text: "Priority label here", layoutPriority: 2 };
  const switched = { type: "switch", value: "x", cases: {}, default: plain };
  assert.equal(row(switched).children[1].w, row(plain).children[1].w);
  assert.equal(row({ ...switched, layoutPriority: 0 }).children[1].w, row({ ...plain, layoutPriority: 0 }).children[1].w);
});

test("a one-line text shares an HStack equally with spacers, like the device", () => {
  // test/probes/spacer.miniapp.json in the Widget renders workflow draws the same rows in 140 pt as
  // "Dezem…", "Deze…  12" and "Dez…".
  const month = { type: "text", size: 15, weight: "semibold", text: "Dezember 2026", lineLimit: 1 };
  const row = (...children: Node[]) => measure({ type: "hstack", spacing: 0, children }, 140).children
    .map(c => c.text?.lines[0]).filter(Boolean);
  assert.deepEqual(row(month, spacer), ["Dezem…"]);
  assert.deepEqual(row(month, { type: "spacer" }, { type: "text", size: 15, text: "12", lineLimit: 1 }), ["Deze…", "12"]);
  assert.deepEqual(row(spacer, month, spacer), ["Dez…"]);
});
