import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { test } from "node:test";
import { designIssues, type Severity } from "../design.js";
import { validateManifest } from "../validate.js";

const root = "../..";
const dir = `${root}/docs/fixtures/design`;
const read = (path: string) => JSON.parse(readFileSync(path, "utf8"));
const index = read(`${dir}/cases.json`);
const rules = (issues: ReturnType<typeof designIssues>, severity: Severity) =>
  issues.filter((issue) => issue.severity === severity).map((issue) => issue.rule);

test("shared design fixtures: pages stay valid and report their rules", () => {
  for (const { file, errors, warnings } of index.pages) {
    const manifest = read(`${root}/docs/fixtures/manifests/v2-web-minimal.json`);
    manifest.web.html = readFileSync(`${dir}/${file}`, "utf8");
    assert.deepEqual(validateManifest(manifest), [], file);
    const issues = designIssues(manifest);
    assert.deepEqual({ errors: rules(issues, "error"), warnings: rules(issues, "warning") }, { errors, warnings }, file);
    for (const issue of issues) assert.equal(issue.path, "web.html", file);
  }
});

test("shared design fixtures: the examples have no errors", () => {
  for (const { file, errors, warnings } of index.manifests) {
    const issues = designIssues(read(`${root}/${file}`));
    assert.deepEqual({ errors: rules(issues, "error"), warnings: rules(issues, "warning") }, { errors, warnings }, file);
  }
});

test("layout apps have no design issues", () => {
  assert.deepEqual(designIssues(read(`${root}/docs/examples/steps.miniapp.json`)), []);
});

test("messages name what to change", () => {
  const issues = designIssues({ web: { html: '<body><div style="width: 800px">x</div></body>' } });
  assert.deepEqual(issues, [{
    severity: "error", rule: "fixed-width", path: "web.html",
    message: "width: 800px is wider than the phone (430 pt); use max-width or a percentage",
  }]);
});
