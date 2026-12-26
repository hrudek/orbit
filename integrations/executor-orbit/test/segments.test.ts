import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { test } from "node:test";
import { decode } from "fast-png";
import { ascent } from "../preview/font.js";
import { preview } from "../preview/index.js";
import { layout, type Node } from "../preview/layout.js";
import { pieces, shares } from "../preview/segments.js";
import { validateManifest } from "../validate.js";

const read = (path: string) => JSON.parse(readFileSync(`../../docs/fixtures/${path}`, "utf8"));
type Case = { note: string; values: (number | null)[]; width: number; spacing?: number; minLength?: number; pieces: number[][] };
const { cases } = read("segmented-bar-layout.json") as { cases: Case[] };

const widget = (node: object, options: object = {}) => ({
  formatVersion: 2, id: "bar", name: "Bar", symbol: "chart.bar", tint: "blue", version: 1, dataBindings: ["health.steps.today"],
  widgets: { background: "#000000", systemMedium: node }, ...options,
});
const bar = (segments: object[], options: object = {}) => ({ type: "segmentedBar", segments, ...options });
const pixels = (node: object) => {
  const { issues, previews } = preview({ manifest: JSON.parse(JSON.stringify(widget(node))), families: ["systemMedium"] });
  assert.deepEqual(issues, []);
  const png = decode(Buffer.from(previews[0].image.data, "base64"));
  return (x: number, y: number) => [...png.data.slice((Math.floor(y * 2) * png.width + Math.floor(x * 2)) * png.channels)].slice(0, 3);
};

for (const { note, values, width, spacing, minLength, pieces: expected } of cases) {
  test(`segments lie where the shared cases say: ${note}`, () => {
    const found = pieces(shares(values), width, spacing, minLength);
    assert.deepEqual(found.map(({ index }) => index), expected.map(([index]) => index));
    found.forEach(({ start, length }, i) => {
      assert.ok(Math.abs(start - expected[i][1]) < 1e-9 && Math.abs(length - expected[i][2]) < 1e-9, JSON.stringify(found[i]));
    });
  });

  test(`the preview draws them within half a point: ${note}`, () => {
    const at = pixels({ ...bar(values.map((value) => ({ value: value ?? "=1 / 0", color: "white" })), { height: 12, spacing, minLength, cornerRadius: 0 }), frame: { width } });
    const left = (364 - width) / 2;
    for (let x = 0.25; x < width; x += 0.5) {
      if (expected.some(([, start, length]) => Math.abs(x - start) < 0.5 || Math.abs(x - start - length) < 0.5)) continue;
      const inside = expected.some(([, start, length]) => x > start && x < start + length);
      assert.equal(at(left + x, 85)[0], inside ? 255 : 0, `${x} pt`);
    }
  });
}

test("a bar fills the width, rounds its ends and draws its track only without values", () => {
  const box = layout(bar([{ value: 1, color: "red" }]) as Node, "root", {}, { w: 100, h: 50 });
  assert.deepEqual([box.w, box.h], [100, 8]);
  const one = pixels(bar([{ value: 1, color: "#FF0000" }], { height: 20, track: "#00FF00" }));
  assert.deepEqual([one(16.5, 75.5), one(16.5, 85), one(182, 85)], [[0, 0, 0], [255, 0, 0], [255, 0, 0]]);
  const square = pixels(bar([{ value: 1, color: "=1 > 0 ? '#FF0000' : 'blue'" }], { height: 20, cornerRadius: 0 }));
  assert.deepEqual(square(16.5, 75.5), [255, 0, 0]);
  assert.deepEqual(pixels(bar([{ value: 0, color: "red" }], { track: "#00FF00" }))(182, 85), [0, 255, 0]);
  assert.deepEqual(pixels(bar([{ value: 0, color: "red" }]))(182, 85), [0, 0, 0]);
});

test("the segmented bar examples preview without a warning", () => {
  const { issues, previews } = preview({ manifest: read("segmented-bar/api-spend.miniapp.json"), device: "standard" });
  assert.deepEqual([issues, previews.map(({ findings }) => findings)], [[], [[]]]);
  assert.deepEqual(validateManifest(read("segmented-bar/edges.miniapp.json")), []);
});

test("bar problems name their field", () => {
  const issues = (segments: object[], options: object = {}) => validateManifest(widget(bar(segments, options))).map(({ path }) => path.replace("widgets.systemMedium", ""));
  const one = { value: 1, color: "red" };
  assert.deepEqual(issues([one]), []);
  assert.deepEqual(issues(Array(21).fill(one)), [".segments"]);
  assert.deepEqual(issues([{ value: 1 }, { color: "red" }]), [".segments[0]", ".segments[1]"]);
  assert.deepEqual(issues([{ value: 1, color: "reddish" }]), [".segments[0].color"]);
  assert.deepEqual(issues([{ value: "weather.nothing", color: "red" }]), [".segments[0].value"]);
  assert.deepEqual(issues([{ value: "=1 +", color: "=1" }]), [".segments[0].value", ".segments[0].color"]);
  assert.deepEqual(issues([{ ...one, label: " " }, { ...one, label: "{weather.nothing}" }]), [".segments[0].label", ".segments[1].label"]);
  for (const label of ["", " ", "\n", "\u0085"]) assert.deepEqual(issues([{ ...one, label }]), [".segments[0].label"], JSON.stringify(label));
  assert.deepEqual(issues([one], { height: 201, spacing: -1, cornerRadius: -1, minLength: -1, track: "greyish" }).sort(),
    [".cornerRadius", ".height", ".minLength", ".spacing", ".track"]);
});

test("firstTextBaseline puts texts of every size on one line and other components on it", () => {
  const text = (size: number): Node => ({ type: "text", text: "9", size });
  const row = layout({ type: "hstack", alignment: "firstTextBaseline", children: [
    text(40), text(18), { type: "vstack", spacing: 0, padding: 3, children: [text(12), text(20)] }, { type: "shape", frame: { width: 10, height: 10 } },
  ] }, "root", {}, { w: 300, h: 100 });
  assert.deepEqual(row.children.map(({ y, baseline }, i) => +(y + (baseline ?? 10)).toFixed(6)), Array(4).fill(+(40 * ascent).toFixed(6)));
});

test("firstTextBaseline is only for an hstack", () => {
  const alignment = "firstTextBaseline", item = { type: "text", text: "9" };
  for (const node of [{ type: "vstack", alignment, children: [] }, { type: "zstack", alignment, children: [] },
    { type: "repeat", count: 2, alignment, item }, { ...item, alignment }]) {
    assert.deepEqual(validateManifest(widget(node)).map(({ path }) => path), ["widgets.systemMedium.alignment"], node.type);
  }
});
