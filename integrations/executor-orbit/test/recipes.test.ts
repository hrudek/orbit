import assert from "node:assert/strict";
import { readdirSync, readFileSync } from "node:fs";
import { test } from "node:test";
import { validateManifest } from "../validate.js";
import { lintManifest, lintWidget } from "./recipe-lint.js";

const dir = "../../docs/examples/";
const recipes = readdirSync(dir).filter(name => name.endsWith(".miniapp.json"))
  .map(file => ({ file, manifest: JSON.parse(readFileSync(dir + file, "utf8")) }));

for (const { file, manifest } of recipes) {
  test(`recipe ${file} is valid and follows the skill's widget rules`, () => {
    assert.deepEqual(validateManifest(manifest), []);
    assert.deepEqual(lintManifest(manifest), []);
  });
}

test("the recipe lint catches each rule it checks", () => {
  const text = { type: "text", text: "x", size: 13, weight: "semibold" };
  const pin = { maxWidth: "infinity", maxHeight: "infinity", alignment: "topLeading" };
  const root = (children: object[], extra: object = {}) => ({ type: "vstack", alignment: "leading", frame: pin, children, ...extra });
  const lint = (family: string, node: object) => lintWidget(family, node as never).map(p => p.replace(/^.*?: /, ""));
  assert.deepEqual(lint("systemSmall", root([text])), []);
  assert.match(lint("systemSmall", { ...root([text]), frame: { maxWidth: "infinity", maxHeight: "infinity" } })[0], /root needs frame/);
  assert.match(lint("systemSmall", { ...root([text]), alignment: "center" })[0], /alignment leading/);
  assert.match(lint("systemSmall", root([{ type: "text", text: "x", style: "caption" }]))[0], /style in a widget/);
  assert.match(lint("systemSmall", root([{ ...text, weight: "bold" }]))[0], /stops at semibold/);
  assert.match(lint("systemSmall", root([{ type: "icon", name: "{weather.hour1.icon}", size: 17 }]))[0], /without matchSymbol/);
  assert.deepEqual(lint("systemSmall", root([{ type: "icon", name: "weather.cloud", size: 17, matchSymbol: true }])), []);
  assert.match(lint("accessoryRectangular", root([text], { expand: "horizontal" })).join(), /expand in a Lock Screen widget/);
  assert.match(lint("accessoryRectangular", root([{ type: "hstack", background: "white", children: [text] }]))[0], /background on the Lock Screen/);
  assert.match(lint("systemSmall", root([{ ...text, minScale: 0.8 }]))[0], /under 11 pt/);
  assert.match(lint("systemSmall", root([{ type: "number", value: "health.steps.today", size: 17 }]))[0], /under 11 pt/);
  assert.match(lint("systemSmall", root([text, { type: "spacer" }, text]))[0], /spacer next to content/);
  assert.deepEqual(lint("systemSmall", root([{ ...text, layoutPriority: 1 }, { type: "spacer" }, { ...text, layoutPriority: 1 }])), []);
  assert.match(lint("systemSmall", root([{ ...text, size: 52, weight: "regular" }]))[0], /at most 48/);
  assert.match(lint("systemSmall", root([{ ...text, size: 48, weight: "bold", design: "rounded" }])).join(), /hero weight bold/);
  assert.deepEqual(lint("systemSmall", root([{ ...text, size: 48, weight: "semibold", design: "rounded" }])), []);
  assert.deepEqual(lint("accessoryCircular", { type: "vstack", children: [text] }), []);
  const onFill = (node: object) => lintWidget("systemSmall", node as never, { ownBackground: true });
  assert.match(onFill(root([text]))[0], /without a palette color/);
  assert.match(onFill(root([{ ...text, color: "secondary" }], { color: "#CDD6F4" }))[0], /without a palette color/);
  assert.deepEqual(onFill(root([{ type: "vstack", when: "=true", children: [text] }], { color: "#CDD6F4" })), []);
  assert.match(lint("systemSmall", root([{ type: "hstack", background: "#CBA6F7", children: [text] }]))[0], /without a palette color/);
});
