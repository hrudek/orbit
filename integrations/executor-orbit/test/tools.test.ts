import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { test } from "node:test";
import { checkManifest, putManifest } from "../index.js";

type Row = Record<string, unknown> & { id: string; revision: number; deleted: number };

/** The statements putManifest runs, on rows in memory. */
function memorySql() {
  const rows = new Map<string, Row>();
  const cursor = (result: unknown[]) => ({ toArray: () => result, one: () => result[0] });
  const exec = (query: string, ...params: unknown[]) => {
    const statement = query.replace(/\s+/g, " ").trim();
    if (statement.startsWith("SELECT COALESCE(MAX(revision), 0)")) {
      return cursor([{ revision: Math.max(0, ...[...rows.values()].map((row) => row.revision)) }]);
    }
    if (statement === "SELECT * FROM miniapps WHERE id = ? AND deleted = 0") {
      const row = rows.get(params[0] as string);
      return cursor(row && row.deleted === 0 ? [row] : []);
    }
    if (statement === "SELECT revision, deleted FROM miniapps WHERE id = ?") {
      const row = rows.get(params[0] as string);
      return cursor(row ? [row] : []);
    }
    if (statement.startsWith("INSERT INTO miniapps")) {
      const [id, name, version, manifest, source, revision, updated_at] = params;
      rows.set(id as string, { id: id as string, name, version, manifest, source, revision: revision as number, updated_at, deleted: 0 });
      return cursor([]);
    }
    if (statement === "UPDATE miniapps SET source = ? WHERE id = ?") {
      rows.get(params[1] as string)!.source = params[0];
      return cursor([]);
    }
    throw new Error(`unexpected statement: ${statement}`);
  };
  return { exec, transaction: <T>(run: () => T) => run() } as unknown as Parameters<typeof putManifest>[0];
}

const tinyTextApp = () => {
  const manifest = JSON.parse(readFileSync("../../docs/fixtures/manifests/v2-web-minimal.json", "utf8"));
  manifest.web.html = readFileSync("../../docs/fixtures/design/tiny-text.html", "utf8");
  return manifest;
};

test("validate reports design issues next to validity", () => {
  const result = checkManifest(tinyTextApp());
  assert.equal(result.valid, true);
  assert.deepEqual(result.issues, []);
  assert.deepEqual(result.designIssues.map((issue) => `${issue.severity} ${issue.rule}`), ["error tiny-text"]);
});

test("put stores an app with design errors and returns them", () => {
  const sql = memorySql();
  const stored = putManifest(sql, { manifest: tinyTextApp(), source: "test", baseRevision: 0 });
  assert.equal(stored.changed, true);
  assert.equal(stored.revision, 1);
  assert.deepEqual(stored.designIssues.map((issue) => issue.rule), ["tiny-text"]);
  const again = putManifest(sql, { manifest: tinyTextApp(), source: "test" });
  assert.equal(again.changed, false);
  assert.deepEqual(again.designIssues.map((issue) => issue.rule), ["tiny-text"]);
});

test("put still rejects an invalid manifest", () => {
  const manifest = tinyTextApp();
  manifest.web.html = "<div>no document</div>";
  assert.throws(() => putManifest(memorySql(), { manifest }), /web\.html: must be an HTML document/);
});
