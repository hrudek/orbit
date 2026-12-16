import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { test } from "node:test";
import { decode } from "fast-png";
import { bindings, format, samples, template } from "../preview/data.js";
import { preview, render, sizes } from "../preview/index.js";
import { reference } from "./reference.js";

const read = (path: string) => JSON.parse(readFileSync(path, "utf8"));
const weather = read("../../docs/examples/weather.miniapp.json");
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

test("weather equal columns lose the sunset minutes at larger type and shift with symbol bounds", () => {
  const { previews } = preview({ manifest: weather });
  const medium = previews.find(p => p.family === "systemMedium")!;
  const cut = medium.findings.find(f => f.rule === "text-truncated" && f.text === "16:25")!;
  assert.equal(cut.path, "widgets.systemMedium.children[1].children[1].children[0]");
  assert.equal(cut.rendered, "16:…");
  assert.equal(cut.dynamicTypeScale, 2);
  assert.ok(cut.required > cut.available);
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
  assert.equal(template(data, "{{{location.place}}} {date.now:time} {state.goal} {calendar.next.title}"), "{Paris} 08:13 42 –");
  assert.equal(samples()["location.place"], "Elmsted");
  assert.equal(format({ "health.dietaryWater.today": 1500 }, "health.dietaryWater.today", "unit"), "1.5\u00a0l");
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
  assert.deepEqual(result.findings.map(f => f.rule).sort(), ["low-contrast", "sibling-overlap", "tiny-text", "widget-overflow"]);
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
