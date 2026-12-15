import assert from "node:assert/strict";
import { readdirSync, readFileSync } from "node:fs";
import { test } from "node:test";
import { Validator } from "@cfworker/json-schema";
import { checkPackage } from "../index.js";
import { assemblePackage, placeholderID } from "../package.js";

type File = { path: string; content?: unknown };
type Case = {
  file: string;
  valid: boolean;
  path?: string;
  note: string;
  publicPaths?: string[];
  generated?: {
    from: string;
    add?: { path: string; repeat: string; count: number };
    replace?: { path: string; prefix: string; repeat: string; count: number; suffix: string };
  };
};

const dir = "../../docs/fixtures/packages";
const read = (path: string) => JSON.parse(readFileSync(path, "utf8"));
const { cases } = read(`${dir}/cases.json`) as { cases: Case[] };

function files(entry: Case): File[] {
  if (!entry.generated) return read(`${dir}/${entry.file}`);
  const { from, add, replace } = entry.generated;
  const base: File[] = read(`${dir}/${from}`);
  if (add) return [...base, { path: add.path, content: add.repeat.repeat(add.count) }];
  return base.map((file) =>
    file.path === replace!.path ? { path: file.path, content: replace!.prefix + replace!.repeat.repeat(replace!.count) + replace!.suffix } : file,
  );
}

for (const entry of cases) {
  test(`package fixture ${entry.file}: ${entry.note}`, () => {
    const result = assemblePackage(files(entry));
    assert.equal(result.valid, entry.valid, JSON.stringify(result.issues));
    if (entry.valid) {
      assert.equal(result.manifest?.id, placeholderID);
      if (entry.publicPaths) assert.deepEqual(result.publicPaths, entry.publicPaths);
    } else {
      assert.ok(result.issues.some((issue) => issue.path === entry.path), `expected an issue at ${entry.path}: ${JSON.stringify(result.issues)}`);
    }
  });
}

test("every fixture file is in cases.json", () => {
  const listed = new Set(cases.filter((entry) => !entry.generated).map((entry) => entry.file));
  const stored = readdirSync(dir).filter((name) => name !== "cases.json");
  assert.deepEqual(stored.sort(), [...listed].sort());
});

test("assembly puts the page into web.html and keeps every other manifest field", () => {
  const result = assemblePackage(read(`${dir}/web-public.json`), "fec556c2-1111-4222-8333-444455556666");
  const page = (read(`${dir}/web-public.json`) as File[]).find((file) => file.path === "ui/index.html")!.content;
  assert.equal(result.manifest?.id, "fec556c2-1111-4222-8333-444455556666");
  assert.deepEqual(result.manifest?.web, { bridgeVersion: 1, html: page });
  assert.equal(result.manifest?.name, "Packliste");
  assert.equal("package" in result.manifest!, false);
});

test("orbit-package.schema.json agrees on orbit.json", () => {
  const validator = new Validator(read("../../docs/orbit-package.schema.json"), "2020-12", false);
  for (const entry of cases.filter((item) => !item.generated)) {
    const orbit = (read(`${dir}/${entry.file}`) as File[]).find((file) => file.path === "orbit.json");
    if (!orbit || typeof orbit.content !== "string") continue;
    let parsed: unknown;
    try {
      parsed = JSON.parse(orbit.content);
    } catch {
      continue;
    }
    const orbitProblem = !entry.valid && (entry.path === "orbit.json" || entry.path === "manifest.id" || entry.path === "manifest.web.html");
    assert.equal(validator.validate(parsed).valid, !orbitProblem, entry.file);
  }
});

test("orbit-package.schema.json describes the file list", () => {
  const schema = read("../../docs/orbit-package.schema.json");
  const validator = new Validator({ $id: schema.$id, $defs: schema.$defs, $ref: "#/$defs/files" }, "2020-12", false);
  for (const entry of cases.filter((item) => !item.generated)) {
    const listProblem = entry.path === "files" || entry.path?.startsWith("files[") ||
      ["object-entry.json", "base64-entry.json"].includes(entry.file);
    if (entry.file === "path-not-nfc.json") continue; // NFC is beyond JSON Schema
    if (entry.valid || listProblem) assert.equal(validator.validate(read(`${dir}/${entry.file}`)).valid, entry.valid, entry.file);
  }
});

test("validate reports design issues of ui/index.html", () => {
  const packageFiles: File[] = read(`${dir}/web.json`);
  const tiny = readFileSync("../../docs/fixtures/design/tiny-text.html", "utf8");
  const result = checkPackage(packageFiles.map((file) => (file.path === "ui/index.html" ? { ...file, content: tiny } : file)));
  assert.equal(result.valid, true, JSON.stringify(result.issues));
  assert.deepEqual(result.designIssues.map((issue) => `${issue.severity} ${issue.rule} ${issue.path}`), ["error tiny-text ui/index.html"]);
});

test("validate rejects something that is not a file list", () => {
  assert.deepEqual(checkPackage({ "orbit.json": "{}" }).issues, [{ path: "files", message: "must be an array of { path, content }" }]);
});
