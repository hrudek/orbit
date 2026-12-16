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
  assert.equal(box.h, 12 * 1.2 + 6);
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
