import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { test } from "node:test";
import { preview } from "../preview/index.js";
import { validateManifest } from "../validate.js";
import { lintManifest, lintWidget } from "./recipe-lint.js";

const skill = readFileSync("skills/orbit-app/SKILL.md", "utf8");
const widgetSection = skill.slice(skill.indexOf("\n## Widgets\n"), skill.indexOf("\n## Manifest\n"));

const keyPattern = /(?<!"(?:name|fallback)": ?")\b(?:health|calendar|contacts|weather|location|reminders|motion|battery)\.[A-Za-z0-9]+(?:\.[A-Za-z0-9]+)*/g;
const keysIn = (text: string) => [...new Set(text.match(keyPattern) ?? [])];

function manifestFor(widgets: Record<string, unknown>, source: string) {
  return {
    formatVersion: 2, id: "snippet", name: "Snippet", symbol: "star", tint: "#CBA6F7", version: 1,
    dataBindings: keysIn(source), widgets,
  };
}
const inRepeat = (node: Record<string, unknown>, source: string) =>
  /\bindex\b/.test(source) ? { type: "repeat", count: 7, item: node } : node;

const weatherGlyph = (key: string) => JSON.stringify({
  type: "icon", name: `{${key}}`, fallback: "weather.cloud", size: 17, matchSymbol: true,
  colors: { cloud: "#CDD6F4", sun: "#F9E2AF", moon: "#B4BEFE", rain: "#74C7EC", snow: "#CDD6F4", fog: "#A6ADC8", bolt: "#F9E2AF", sunrise: "#F9E2AF", sunset: "#FAB387" },
});

// A fence with its weather glyphs written out and its "…" placeholders dropped.
function snippet(fence: string) {
  const text = fence.replace(/G\(([\w.]+)\)/g, (_, key: string) => weatherGlyph(key)).replace(/,?\s*"…[^"]*"/g, "");
  return { text, parsed: JSON.parse(text.trimStart().startsWith("{") ? text : `{${text}}`) as Record<string, unknown> };
}

const fences = [...widgetSection.matchAll(/```json\n([\s\S]*?)```/g)].map((match) => match[1]);

test("the widget section has JSON snippets", () => assert.ok(fences.length >= 5, String(fences.length)));

for (const [index, fence] of fences.entries()) {
  test(`widget JSON snippet ${index + 1} validates`, () => {
    const { text, parsed } = snippet(fence);
    const widgets = "type" in parsed ? { systemSmall: parsed } : parsed;
    assert.deepEqual(validateManifest(manifestFor(widgets, text)), []);
  });

  test(`widget JSON snippet ${index + 1} previews without findings`, () => {
    const { text, parsed } = snippet(fence);
    // A single component (a row, a ring) goes in a large widget, where it has the room it is written for.
    const widgets = "type" in parsed ? { systemLarge: parsed } : parsed;
    for (const device of ["max", "standard"]) {
      for (const { family, findings } of preview({ manifest: manifestFor(widgets, text), device, now: "2026-12-16T16:05:00+01:00" }).previews) {
        const left = findings.filter((f) => f.rule !== "sf-symbol-approximate");
        assert.deepEqual(left, [], `${device} ${family}`);
      }
    }
  });
}

for (const [index, fence] of fences.entries()) {
  test(`widget JSON snippet ${index + 1} follows the rules the recipe lint checks`, () => {
    const { parsed } = snippet(fence);
    const problems = "type" in parsed ? lintWidget("systemLarge", parsed, { pinRoot: false }) : lintManifest({ widgets: parsed });
    assert.deepEqual(problems, []);
  });
}

const spans = [...new Set([...widgetSection.matchAll(/`([^`\n]+)`/g)].map((match) => match[1]))];
const fieldSpans = spans.filter((span) => /^"\w+": "=/.test(span));
const templateSpans = spans.filter((span) => span.includes("{=") && !/…|expression/.test(span));

test("the widget section has expression snippets", () => {
  assert.ok(fieldSpans.length >= 8, fieldSpans.join("\n"));
  assert.ok(templateSpans.length >= 4, templateSpans.join("\n"));
});

const shapeFields = new Set(["fill", "stroke"]);
for (const span of fieldSpans) {
  test(`expression snippet ${span} validates`, () => {
    const field = JSON.parse(`{${span}}`) as Record<string, string>;
    const name = Object.keys(field)[0];
    const node = name === "value" ? { type: "number", ...field }
      : shapeFields.has(name) ? { type: "shape", shape: "rectangle", ...field }
      : { type: "vstack", children: [{ type: "text", text: "x" }], ...field };
    assert.deepEqual(validateManifest(manifestFor({ systemSmall: inRepeat(node, span) }, span)), []);
  });
}

for (const span of templateSpans) {
  test(`template snippet ${span} validates`, () => {
    const node = inRepeat({ type: "text", text: span }, span);
    assert.deepEqual(validateManifest(manifestFor({ systemSmall: node }, span)), []);
  });
}

const querySection = skill.slice(skill.indexOf("\n## Queries\n"), skill.indexOf("\n## Actions\n"));
const queryReference = readFileSync("skills/orbit-app/references/queries.md", "utf8");
const queryFences = [...(querySection + queryReference).matchAll(/```json\n([\s\S]*?)```/g)].map((match) => match[1]);
test("the Queries section and references/queries.md have their examples", () => assert.equal(queryFences.length, 4));
for (const [index, fence] of queryFences.entries()) {
  test(`Queries example ${index + 1} validates and previews without findings`, () => {
    const manifest = { formatVersion: 2, id: "queries", name: "Queries", symbol: "calendar", tint: "#CBA6F7", version: 1, dataBindings: [], ...JSON.parse(fence) };
    assert.deepEqual(validateManifest(manifest), []);
    for (const { family, findings } of preview({ manifest, now: "2026-12-16T16:05:00+01:00" }).previews) {
      assert.deepEqual(findings.filter((f) => f.rule !== "sf-symbol-approximate"), [], family);
    }
  });
}
