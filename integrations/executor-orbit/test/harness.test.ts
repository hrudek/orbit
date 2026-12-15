import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { mkdirSync, mkdtempSync, readFileSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { test } from "node:test";

const skill = readFileSync("skills/orbit-app/SKILL.md", "utf8");
const harness = skill.split("`harness.mjs`:\n\n```js\n")[1].split("\n```\n")[0];

/** Writes the skill's harness and a fixture package as `app/` beside it, and runs it without a browser. */
function runHarness(fixture: string) {
  const dir = mkdtempSync(join(tmpdir(), "orbit-harness-"));
  writeFileSync(join(dir, "harness.mjs"), harness);
  for (const file of JSON.parse(readFileSync(`../../docs/fixtures/packages/${fixture}`, "utf8")) as { path: string; content: string }[]) {
    mkdirSync(dirname(join(dir, "app", file.path)), { recursive: true });
    writeFileSync(join(dir, "app", file.path), file.content);
  }
  return spawnSync(process.execPath, ["harness.mjs", "app", "--no-browser"], { cwd: dir, encoding: "utf8" });
}

for (const fixture of ["layout.json", "widget-only.json"]) {
  test(`the harness accepts the page-less package ${fixture} without a browser`, () => {
    const run = runHarness(fixture);
    assert.equal(run.status, 0, run.stdout + run.stderr);
    assert.match(run.stdout, /^NO PAGE: /);
  });
}

test("the harness rejects a page without manifest.web", () => {
  const run = runHarness("page-without-web.json");
  assert.equal(run.status, 1);
  assert.match(run.stderr, /ui\/index\.html without manifest\.web/);
});

test("the harness builds test.html for a web package", () => {
  const run = runHarness("web-public.json");
  assert.equal(run.status, 2, run.stdout + run.stderr);
  assert.match(run.stdout, /NOT TESTED: --no-browser/);
});

test("a missing package file fails every run, offline included", () => {
  assert.ok(harness.includes('if (url.origin === origin && r.status() >= 400) errors.push(`missing package file: ${url.pathname} (${r.status()})`);'));
  assert.ok(!/run\.offline[^\n]*missing package file/.test(harness));
});
