import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { test } from "node:test";
import { externalResources, templateKeys, validateManifest } from "../validate.js";

const read = (path: string) => JSON.parse(readFileSync(path, "utf8"));
const hallo = () => read("examples/hallo-orbit.json");

test("accepts the steps example and the Hallo Orbit example", () => {
  assert.deepEqual(validateManifest(read("../../docs/examples/steps.miniapp.json")), []);
  assert.deepEqual(validateManifest(hallo()), []);
});

test("accepts the sleep example and generic Health keys", () => {
  assert.deepEqual(validateManifest(read("../../docs/examples/sleep.miniapp.json")), []);
  const manifest = hallo();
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
  const manifest = hallo();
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

test("explains unknown and non-numeric Health keys", () => {
  const manifest = hallo();
  manifest.dataBindings = ["health.heartRate.today", "health.workout.last.type"];
  manifest.layout.children.push({ type: "number", value: "health.workout.last.type" });
  const messages = validateManifest(manifest).map((issue) => `${issue.path}: ${issue.message}`);
  assert.deepEqual(messages, [
    'dataBindings[0]: unknown data key "health.heartRate.today"; see "Data keys" in the miniapps skill',
    'layout.children[3].text: "health.steps.today" is missing from dataBindings',
    'layout.children[4].value: "health.workout.last.type" is not a number',
  ]);
});

test("names the field of a wrong option", () => {
  const manifest = hallo();
  manifest.layout.children[1].style = "huge";
  manifest.tint = "rainbow";
  const paths = validateManifest(manifest).map((issue) => issue.path);
  assert.ok(paths.includes("layout.children[1].style"), paths.join());
  assert.ok(paths.includes("tint"), paths.join());
});

test("reports unknown components and missing required fields", () => {
  const manifest = hallo();
  manifest.layout.children.push({ type: "slider", label: "Hi" }, { type: "ring", value: 1 });
  delete manifest.name;
  const issues = validateManifest(manifest);
  assert.ok(issues.some((issue) => issue.path === "layout.children[4].type" && /unknown component type "slider"/.test(issue.message)));
  assert.ok(issues.some((issue) => issue.path === "layout.children[5]" && /goal/.test(issue.message)));
  assert.ok(issues.some((issue) => /name/.test(issue.message)));
});

test("checks bindings and templates like MiniAppValidator", () => {
  const manifest = hallo();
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
  const manifest = hallo();
  manifest.name = "  \t";
  assert.deepEqual(validateManifest(manifest), [{ path: "name", message: "must not be only whitespace" }]);
});

test("parses templates like TextTemplate.swift", () => {
  assert.deepEqual(templateKeys("{{x}} {a} {b:number}"), ["a", "b"]);
  assert.match(templateKeys("{a") as string, /unclosed/);
  assert.match(templateKeys("a}") as string, /unmatched/);
  assert.match(templateKeys("{ }") as string, /empty/);
});

test("the skill's example is examples/hallo-orbit.json", () => {
  const skill = readFileSync("skills/miniapps/SKILL.md", "utf8");
  const example = JSON.parse(skill.match(/```json\n([\s\S]*?)```/)![1]);
  assert.deepEqual(example, hallo());
});

test("accepts the water example with actions, a form and state", () => {
  assert.deepEqual(validateManifest(read("../../docs/examples/water.miniapp.json")), []);
});

const withActions = (node: Record<string, unknown>, extra: Record<string, unknown> = {}) => {
  const manifest = { ...hallo(), ...extra };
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
  const manifest = hallo();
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
  for (const url of ["shortcuts://run-shortcut?name=x", "ftp://example.com", "javascript:alert(1)", "HTTPS://example.com"]) {
    assert.ok(link(url).some((issue) => issue.path.startsWith("layout.children[4].actions[0].params.url")), url);
  }
});

test("version 1 issues match main's validator exactly", () => {
  // Inputs and issues recorded with the validator before formatVersion 2 entered the shared schema.
  for (const { name, manifest, issues } of read("test/v1-issues.golden.json")) {
    assert.deepEqual(validateManifest(manifest), issues, name);
  }
});

test("rejects formatVersion 2 until the phone runs web apps", () => {
  for (const file of ["v2-web-minimal.json", "v2-web-full.json"]) {
    assert.deepEqual(validateManifest(read(`../../docs/fixtures/manifests/${file}`)), [
      { path: "formatVersion", message: "formatVersion 2 is not accepted yet" },
    ]);
  }
  assert.deepEqual(validateManifest(read("../../docs/fixtures/manifests/v1-layout.json")), []);
});

test("shared manifest fixtures", () => {
  // Version 2 is refused as a whole until the Executor checks web apps; version 1 cases keep their meaning.
  const notYet = [{ path: "formatVersion", message: "formatVersion 2 is not accepted yet" }];
  const dir = "../../docs/fixtures/manifests";
  const index = read(`${dir}/cases.json`);
  for (const { file, valid } of index.cases) {
    const manifest = read(`${dir}/${file}`);
    const issues = validateManifest(manifest);
    if (manifest.formatVersion === 2) assert.deepEqual(issues, notYet, file);
    else if (valid) assert.deepEqual(issues, [], file);
    else assert.notDeepEqual(issues, [], file);
  }
  for (const { name, from, html } of index.generated) {
    const manifest = read(`${dir}/${from}`);
    const fill = html.utf8Bytes - Buffer.byteLength(html.prefix) - Buffer.byteLength(html.suffix);
    manifest.web.html = html.prefix + html.repeat.repeat(fill / Buffer.byteLength(html.repeat)) + html.suffix;
    assert.equal(Buffer.byteLength(manifest.web.html), html.utf8Bytes, name);
    assert.deepEqual(validateManifest(manifest), notYet, name);
  }
});

test("the page rule matches the iOS app on the shared fixtures", () => {
  const dir = "../../docs/fixtures/manifests";
  for (const { file, valid, path } of read(`${dir}/cases.json`).cases) {
    const html = read(`${dir}/${file}`).web?.html;
    if (typeof html !== "string" || !html.includes("<html")) continue;
    const blocked = !valid && path === "web.html";
    assert.equal(externalResources(html).length > 0, blocked, file);
  }
  assert.deepEqual(externalResources(`<script src="data:,1"></script><link/href=x><base><script a"b="c>" src=x>`), [
    "<script src>", "<link href>", "<base>", "<script src>",
  ]);
});
