import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { test } from "node:test";
import { designIssues, designIssuesInPage, type DesignIssue, type Severity } from "../design.js";
import { validateManifest } from "../validate.js";

const root = "../..";
const dir = `${root}/docs/fixtures/design`;
const read = (path: string) => JSON.parse(readFileSync(path, "utf8"));
const index = read(`${dir}/cases.json`);
const rules = (issues: DesignIssue[], severity: Severity) =>
  issues.filter((issue) => issue.severity === severity).map((issue) => issue.rule);
const found = (issues: DesignIssue[]) => ({ errors: rules(issues, "error"), warnings: rules(issues, "warning") });

test("shared design fixtures: pages stay valid and report their rules", () => {
  for (const { file, errors, warnings } of index.pages) {
    const manifest = read(`${root}/docs/fixtures/manifests/v2-web-minimal.json`);
    manifest.web.html = readFileSync(`${dir}/${file}`, "utf8");
    assert.deepEqual(validateManifest(manifest), [], file);
    const issues = designIssues(manifest);
    assert.deepEqual(found(issues), { errors, warnings }, file);
    for (const issue of issues) assert.equal(issue.path, "web.html", file);
  }
});

test("shared design fixtures: the examples have no errors", () => {
  for (const { file, errors, warnings } of index.manifests) {
    assert.deepEqual(found(designIssues(read(`${root}/${file}`))), { errors, warnings }, file);
  }
});

test("shared design fixtures: large adversarial pages are checked in linear time", () => {
  for (const { name, prefix, repeat, suffix, minUtf8Bytes, maxMilliseconds, errors, warnings } of index.generated) {
    const parts = [prefix];
    for (let i = 0, bytes = Buffer.byteLength(prefix + suffix); bytes < minUtf8Bytes; i++) {
      parts.push(repeat.replaceAll("{i}", String(i)));
      bytes += Buffer.byteLength(parts[parts.length - 1]);
    }
    const page = parts.join("") + suffix;
    const started = performance.now();
    const issues = designIssuesInPage(page);
    const elapsed = performance.now() - started;
    assert.ok(elapsed < maxMilliseconds, `${name}: ${elapsed} ms`);
    assert.deepEqual(found(issues), { errors, warnings }, name);
  }
});

test("layout apps have no design issues", () => {
  assert.deepEqual(designIssues(read(`${root}/docs/examples/steps.miniapp.json`)), []);
});

test("messages name what to change", () => {
  assert.deepEqual(designIssuesInPage('<body><div style="width: 800px">x</div></body>'), [{
    severity: "warning", rule: "fixed-width", path: "web.html",
    message: "width: 800px is wider than the phone (430 pt); add max-width: 100% or use a percentage",
  }]);
});
