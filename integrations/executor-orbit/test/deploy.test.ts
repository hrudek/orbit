import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { mkdirSync, mkdtempSync, rmSync, symlinkSync, writeFileSync } from "node:fs";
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
