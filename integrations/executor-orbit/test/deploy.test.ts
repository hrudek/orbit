import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { mkdirSync, mkdtempSync, readdirSync, readFileSync, rmSync, symlinkSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join, resolve } from "node:path";
import { test } from "node:test";

test("the deploy set holds every imported module and type-checks on its own", () => {
  const files: { path: string; content: string }[] = JSON.parse(execFileSync(process.execPath, ["scripts/deploy-files.mjs"], { encoding: "utf8", maxBuffer: 64 * 1024 * 1024 }));
  const paths = files.map(f => f.path);
  for (const path of ["index.ts", "preview/index.ts", "preview/inter.json", "preview/catalog.json", "preview/INTER-LICENSE.txt", "README.md"]) {
    assert.ok(paths.includes(path), path);
  }
  assert.ok(!paths.some(p => p.startsWith("test/") || p.startsWith("scripts/")));
  const dir = mkdtempSync(join(tmpdir(), "orbit-deploy-"));
  try {
    for (const { path, content } of files) {
      mkdirSync(dirname(join(dir, path)), { recursive: true });
      writeFileSync(join(dir, path), content);
    }
    symlinkSync(resolve("node_modules"), join(dir, "node_modules"), "dir");
    execFileSync(process.execPath, [resolve("node_modules/typescript/bin/tsc"), "--ignoreConfig", "--noEmit", "--resolveJsonModule",
      "--strict", "--skipLibCheck", "--module", "nodenext", "--moduleResolution", "nodenext", "--target", "es2022", "--types", "node",
      "index.ts"], { cwd: dir, stdio: "pipe" });
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
});

test("the deploy set ships every widget recipe without its id, and the skill lists each one", () => {
  const files: { path: string; content: string }[] = JSON.parse(execFileSync(process.execPath, ["scripts/deploy-files.mjs"], { encoding: "utf8", maxBuffer: 64 * 1024 * 1024 }));
  const examples = readdirSync("../../docs/examples").filter(name => name.endsWith(".miniapp.json"));
  const recipes = files.filter(f => f.path.startsWith("skills/orbit-app/recipes/"));
  assert.deepEqual(recipes.map(f => f.path), examples.map(name => `skills/orbit-app/recipes/${name.replace(/\.miniapp\.json$/, ".json")}`).sort());
  for (const { path, content } of recipes) {
    const { id, ...manifest } = JSON.parse(readFileSync(`../../docs/examples/${path.split("/").at(-1)!.replace(/\.json$/, ".miniapp.json")}`, "utf8"));
    assert.ok(id, path);
    assert.deepEqual(JSON.parse(content), manifest, path);
  }
  const skill = readFileSync("skills/orbit-app/SKILL.md", "utf8");
  const section = skill.slice(skill.indexOf("\n### Recipes\n"), skill.indexOf("\n## Manifest\n"));
  const listed = [...section.matchAll(/^\| `(recipes\/[\w-]+\.json)` \|/gm)].map(m => `skills/orbit-app/${m[1]}`).sort();
  assert.deepEqual(listed, recipes.map(f => f.path));
  for (const [, file] of skill.matchAll(/file: "(recipes\/[\w-]+\.json)"/g)) assert.ok(recipes.some(f => f.path.endsWith(file)), file);
  assert.ok(!skill.includes("docs/examples"), "the skill points at the repository instead of its reference files");
});

test("the skill's reference files ship, are each named in SKILL.md and fit one tool response", () => {
  const files: { path: string; content: string }[] = JSON.parse(execFileSync(process.execPath, ["scripts/deploy-files.mjs"], { encoding: "utf8", maxBuffer: 64 * 1024 * 1024 }));
  const skill = readFileSync("skills/orbit-app/SKILL.md", "utf8");
  const references = files.filter(f => f.path.startsWith("skills/orbit-app/references/"));
  assert.deepEqual(references.map(f => f.path.split("/").at(-1)).sort(), ["actions.md", "data-keys.md", "harness.md", "queries.md", "web-page.md"]);
  for (const { path, content } of references) {
    const name = path.replace("skills/orbit-app/", "");
    assert.ok(skill.includes(`| \`${name}\` |`), `${name} is missing from the reference table`);
    assert.ok(skill.includes(`file: "${name}"`), `${name} has no skills() call`);
    assert.ok(content.length < 50_000, `${name} has ${content.length} characters`);
  }
  for (const [, file] of skill.matchAll(/file: "(references\/[\w-]+\.md)"/g)) assert.ok(references.some(f => f.path.endsWith(file)), file);
  assert.ok(skill.length < 75_000, `SKILL.md has ${skill.length} characters`);
});
