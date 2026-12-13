import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { test } from "node:test";
import { templateKeys, validateManifest } from "../validate.js";

const read = (path: string) => JSON.parse(readFileSync(path, "utf8"));
const hallo = () => read("examples/hallo-orbit.json");

test("accepts the built-in Schritte manifest and the Hallo Orbit example", () => {
  assert.deepEqual(validateManifest(read("../../Orbit/MiniApps/steps.miniapp.json")), []);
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
  manifest.layout.children.push({ type: "button", label: "Hi" }, { type: "ring", value: 1 });
  delete manifest.name;
  const issues = validateManifest(manifest);
  assert.ok(issues.some((issue) => issue.path === "layout.children[4].type" && /unknown component type "button"/.test(issue.message)));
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
