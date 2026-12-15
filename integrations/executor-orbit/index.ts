import {
  defineApp,
  json,
  mutation,
  number,
  object,
  query,
  router,
  string,
  type MutationContext,
  type QueryContext,
} from "apps";
import { designIssues } from "./design.js";
import { assemblePackage } from "./package.js";
import { baseRevisionConflict, pageChanges, utf8Bytes } from "./revision.js";
import { validateManifest, type Issue } from "./validate.js";

const requirements = {};
type Query = QueryContext<typeof requirements>;
type Mutation = MutationContext<typeof requirements>;

type Row = {
  id: string;
  name: string;
  version: number;
  manifest: string | null;
  source: string;
  revision: number;
  updated_at: string;
  deleted: number;
};

const manifestInput = json();
const idInput = string({ description: "App id, e.g. hallo-orbit" });

function describeIssues(issues: Issue[]): string {
  const shown = issues.slice(0, 25).map((issue) => `- ${issue.path}: ${issue.message}`);
  if (issues.length > shown.length) shown.push(`- … and ${issues.length - shown.length} more`);
  return `Invalid app manifest (${issues.length} problem${issues.length === 1 ? "" : "s"}). ` +
    `Read the orbit skill "orbit-app" for the format.\n${shown.join("\n")}`;
}

function currentRevision(sql: Query["sql"]): number {
  return sql.exec<{ revision: number }>("SELECT COALESCE(MAX(revision), 0) AS revision FROM miniapps").one().revision;
}

function liveRow(sql: Query["sql"], id: string): Row | undefined {
  return sql.exec<Row>("SELECT * FROM miniapps WHERE id = ? AND deleted = 0", id).toArray()[0];
}

const summary = (row: Row) => ({
  id: row.id,
  name: row.name,
  version: row.version,
  revision: row.revision,
  updatedAt: row.updated_at,
  source: row.source,
});

const list = query(
  {
    description: "List stored apps (id, name, version, revision, updatedAt, source) and the store's revision",
    input: object({}),
  },
  async ({ sql }: Query) => ({
    revision: currentRevision(sql),
    miniapps: sql
      .exec<Row>("SELECT * FROM miniapps WHERE deleted = 0 ORDER BY name COLLATE NOCASE, id")
      .toArray()
      .map(summary),
  }),
);

const get = query(
  { description: "Read one stored app with its full manifest", input: object({ id: idInput }) },
  async ({ sql }: Query, { id }) => {
    const row = liveRow(sql, id);
    if (!row) throw new Error(`No app with id "${id}". miniapps.list shows the stored ids.`);
    return { ...summary(row), manifest: JSON.parse(row.manifest!) };
  },
);

const validate = query(
  {
    description:
      "Check an app manifest without storing it; returns every problem with its path, and for a web app the " +
      "designIssues (error or warning) that make it look less native. Design issues never make it invalid; fix the errors.",
    input: object({ manifest: manifestInput }),
  },
  async (_ctx: Query, { manifest }) => checkManifest(manifest),
);

export function checkManifest(manifest: unknown) {
  const issues = validateManifest(manifest);
  return { valid: issues.length === 0, issues, designIssues: designIssues(manifest) };
}

const validatePackage = query(
  {
    description:
      "Check an Orbit app package (the files of an Executor app named \"Orbit · <Name>\") before you deploy it: pass " +
      "every source file as { path, content }. Assembles orbit.json's manifest with a placeholder id and ui/index.html " +
      "as web.html, then runs the manifest check. Returns { valid, issues: [{ path, message }], designIssues, publicPaths }; " +
      "fix every issue and every design error. Stores nothing. The orbit skill \"orbit-app\" has the format.",
    input: object({ files: json() }),
  },
  async (_ctx: Query, { files }) => checkPackage(files),
);

export function checkPackage(files: unknown) {
  const { valid, issues, designIssues, publicPaths } = assemblePackage(files);
  return { valid, issues, designIssues, publicPaths };
}

const put = mutation(
  {
    description:
      "Create or replace an app. Validates the manifest against the Orbit format (formatVersion 1, or 2 for a web app) and " +
      "rejects it with every problem listed; raise manifest.version on each change. The result lists designIssues " +
      "(see validate), which never reject the app. " +
      "Pass baseRevision (the revision you last read, 0 for a new app) to fail with MINIAPP_CONFLICT instead of " +
      "replacing a newer version.",
    input: object({
      manifest: manifestInput,
      source: string({ description: "Who published it, e.g. \"t3-code thread <id>\" or \"claude\"" }).optional(),
      baseRevision: number({ description: "Revision this change is based on, 0 for a new app; omit to replace unconditionally" }).optional(),
    }),
  },
  async ({ sql }: Mutation, input) => putManifest(sql, input),
);

export function putManifest(
  sql: Mutation["sql"],
  { manifest, source, baseRevision }: { manifest: unknown; source?: string; baseRevision?: number },
) {
  const issues = validateManifest(manifest);
  if (issues.length > 0) throw new Error(describeIssues(issues));
  const design = { designIssues: designIssues(manifest) };
  const { id, name, version } = manifest as { id: string; name: string; version: number };
  const text = JSON.stringify(manifest);
  return sql.transaction(() => {
    const existing = liveRow(sql, id);
    if (existing && existing.manifest === text) {
      if (source !== undefined && source !== existing.source) {
        sql.exec("UPDATE miniapps SET source = ? WHERE id = ?", source, id);
      }
      return { ...summary(liveRow(sql, id)!), changed: false, ...design };
    }
    const stored = sql.exec<{ revision: number; deleted: number }>("SELECT revision, deleted FROM miniapps WHERE id = ?", id).toArray()[0];
    const conflict = baseRevisionConflict(id, stored && { revision: stored.revision, deleted: stored.deleted === 1 }, baseRevision);
    if (conflict) throw new Error(conflict);
    const revision = currentRevision(sql) + 1;
    const updatedAt = new Date().toISOString();
    sql.exec(
      `INSERT INTO miniapps (id, name, version, manifest, source, revision, updated_at, deleted)
       VALUES (?, ?, CAST(? AS INTEGER), ?, ?, CAST(? AS INTEGER), ?, 0)
       ON CONFLICT (id) DO UPDATE SET name = excluded.name, version = excluded.version,
         manifest = excluded.manifest, source = excluded.source, revision = excluded.revision,
         updated_at = excluded.updated_at, deleted = 0`,
      id, name, version, text, source ?? "unknown", revision, updatedAt,
    );
    return { ...summary(liveRow(sql, id)!), changed: true, ...design };
  });
}

const remove = mutation(
  { description: "Delete a stored app; the phone removes it on its next sync", input: object({ id: idInput }) },
  async ({ sql }: Mutation, { id }) => {
    return sql.transaction(() => {
      if (!liveRow(sql, id)) return { deleted: false, revision: currentRevision(sql) };
      const revision = currentRevision(sql) + 1;
      sql.exec(
        "UPDATE miniapps SET deleted = 1, manifest = NULL, revision = CAST(? AS INTEGER), updated_at = ? WHERE id = ?",
        revision, new Date().toISOString(), id,
      );
      return { deleted: true, revision };
    });
  },
);

/** Rows as change-feed entries, parsed one at a time so a page stops reading where it is cut. */
function* changeRows(rows: Iterable<Row>) {
  for (const row of rows) {
    yield row.deleted
      ? { id: row.id, revision: row.revision, updatedAt: row.updated_at, deleted: true as const }
      : { ...summary(row), deleted: false as const, manifest: JSON.parse(row.manifest!) as unknown };
  }
}

const changes = query(
  {
    description:
      "Everything changed after a revision, for phone sync: pass the last revision you saw (0 for all). " +
      "Each change has the manifest, or deleted: true. A page holds about 4 MB of changes: pass the returned revision " +
      "again while hasMore is true.",
    input: object({ sinceRevision: number({ description: "Last revision the caller has, 0 for everything" }).default(0) }),
  },
  async ({ sql }: Query, { sinceRevision }) => {
    const rows = sql.exec<Row>("SELECT * FROM miniapps WHERE revision > ? ORDER BY revision", sinceRevision);
    const { page, cursor, hasMore } = pageChanges(changeRows(rows), (change) => utf8Bytes(JSON.stringify(change)), currentRevision(sql));
    return { revision: cursor, changes: page, hasMore };
  },
);

export default defineApp(requirements, {
  tools: router(
    {
      validate: validatePackage,
      miniapps: router(
        { list, get, validate, put, delete: remove, changes },
        {
          title: "Orbit apps",
          description: "App manifests the Orbit iPhone app syncs and draws without an app update.",
        },
      ),
    },
    {
      title: "Orbit",
      description: "The owner's personal iOS app Orbit.",
    },
  ),
});
