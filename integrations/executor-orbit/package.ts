// An Orbit app package: the source files of an Executor app whose slug starts with `orbit-`.
// docs/miniapp-format.md ("Package") is the contract; docs/fixtures/packages/ are the shared cases.
import { designIssues, type DesignIssue } from "./design.js";
import { utf8Bytes } from "./revision.js";
import { validateManifest, type Issue } from "./validate.js";

/** The id `validate` assembles with; the phone uses the UUID of the Executor app id instead. */
export const placeholderID = "orbit-package";
export const maxPackageFiles = 200;
export const maxPublicBytes = 4 * 1024 * 1024;
export const publicPrefix = "ui/public/";
const uuidPattern = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const packageKeys = new Set(["formatVersion", "build", "publishID"]);

export type PackageResult = {
  valid: boolean;
  /** Paths are file paths (`orbit.json`, `ui/index.html`, `ui/public/app.js`), `files[<n>]`, or `manifest.<path>`. */
  issues: Issue[];
  designIssues: DesignIssue[];
  /** The assembled manifest (with the placeholder id), when the package could be assembled. */
  manifest?: Record<string, unknown>;
  /** Paths served from `ui/public/`, as the page requests them (`/app.js`). */
  publicPaths: string[];
};

const isObject = (value: unknown): value is Record<string, unknown> =>
  typeof value === "object" && value !== null && !Array.isArray(value);

/** Why a path is not a valid package path, or undefined when it is. */
export function pathProblem(path: string): string | undefined {
  if (path.length === 0) return "must not be empty";
  if (path.startsWith("/")) return "must be relative";
  if (path.includes("\\")) return "must use / and no backslash";
  if (path.includes("%")) return "must not contain %";
  if (path.normalize("NFC") !== path) return "must be in Unicode NFC";
  if (path.split("/").some((segment) => segment === "" || segment === "." || segment === "..")) {
    return "must not have empty, . or .. segments";
  }
  return undefined;
}

/** The key two paths must not share: NFC, lowercased, then ß → ss and ς → σ (a full case fold for these pairs). */
export function foldPath(path: string): string {
  return path.normalize("NFC").toLowerCase().replace(/ß/g, "ss").replace(/ς/g, "σ");
}

/** Checks a package's files and assembles its manifest: `orbit.json` manifest + id + `web.html` from `ui/index.html`. */
export function assemblePackage(files: unknown, id = placeholderID): PackageResult {
  const issues: Issue[] = [];
  const result = (manifest?: Record<string, unknown>, publicPaths: string[] = []): PackageResult => ({
    valid: issues.length === 0,
    issues,
    designIssues: manifest ? designIssues(manifest).map((issue) => ({ ...issue, path: "ui/index.html" })) : [],
    manifest,
    publicPaths,
  });
  if (!Array.isArray(files)) {
    issues.push({ path: "files", message: "must be an array of { path, content }" });
    return result();
  }
  if (files.length > maxPackageFiles) issues.push({ path: "files", message: `${files.length} files, at most ${maxPackageFiles}` });

  const byPath = new Map<string, string>();
  const folded = new Map<string, string>();
  let publicBytes = 0;
  files.forEach((entry, index) => {
    const at = `files[${index}]`;
    if (!isObject(entry) || typeof entry.path !== "string") {
      issues.push({ path: at, message: "must be { path, content } with a string path" });
      return;
    }
    const { path, content } = entry;
    const problem = pathProblem(path);
    if (problem) {
      issues.push({ path: at, message: `path "${path}" ${problem}` });
      return;
    }
    const key = foldPath(path);
    if (folded.has(key)) {
      issues.push({ path, message: `duplicates "${folded.get(key)}" (paths are compared after case folding)` });
      return;
    }
    folded.set(key, path);
    if (typeof content !== "string" || Object.keys(entry).some((name) => name !== "path" && name !== "content")) {
      issues.push({ path, message: "must be a text file: { path, content } with string content (no object or binary entry)" });
      return;
    }
    if (content.includes("\u0000")) {
      issues.push({ path, message: "is binary; only text files are allowed" });
      return;
    }
    if (path.startsWith(publicPrefix)) publicBytes += utf8Bytes(content);
    byPath.set(path, content);
  });
  if (publicBytes > maxPublicBytes) issues.push({ path: publicPrefix, message: `${publicBytes} bytes of public files, at most ${maxPublicBytes}` });

  const publicPaths = [...byPath.keys()].filter((path) => path.startsWith(publicPrefix)).map((path) => "/" + path.slice(publicPrefix.length)).sort();
  const orbitJSON = byPath.get("orbit.json");
  if (orbitJSON === undefined) {
    issues.push({ path: "orbit.json", message: "missing; an Orbit app has orbit.json at its root" });
    return result(undefined, publicPaths);
  }
  let parsed: unknown;
  try {
    parsed = JSON.parse(orbitJSON);
  } catch (error) {
    issues.push({ path: "orbit.json", message: `is not JSON: ${(error as Error).message}` });
    return result(undefined, publicPaths);
  }
  if (!isObject(parsed)) {
    issues.push({ path: "orbit.json", message: "must be an object { package, manifest }" });
    return result(undefined, publicPaths);
  }
  for (const key of Object.keys(parsed)) {
    if (key !== "package" && key !== "manifest") issues.push({ path: "orbit.json", message: `unknown field "${key}"` });
  }
  const meta = parsed.package;
  if (!isObject(meta)) issues.push({ path: "orbit.json", message: 'missing "package": { formatVersion: 1 }' });
  else {
    if (meta.formatVersion !== 1) issues.push({ path: "orbit.json", message: "package.formatVersion must be 1" });
    for (const key of Object.keys(meta)) if (!packageKeys.has(key)) issues.push({ path: "orbit.json", message: `unknown field "package.${key}"` });
    for (const key of ["build", "publishID"]) {
      if (meta[key] !== undefined && (typeof meta[key] !== "string" || !uuidPattern.test(meta[key] as string))) {
        issues.push({ path: "orbit.json", message: `package.${key} must be a full UUID` });
      }
    }
  }
  const manifest = parsed.manifest;
  if (!isObject(manifest)) {
    issues.push({ path: "orbit.json", message: 'missing "manifest": the app manifest without id and web.html' });
    return result(undefined, publicPaths);
  }
  if ("id" in manifest) issues.push({ path: "manifest.id", message: "must not be set; the id comes from the Executor app" });
  const web = manifest.web;
  if (isObject(web) && "html" in web) issues.push({ path: "manifest.web.html", message: "must not be set; the page is ui/index.html" });
  const page = byPath.get("ui/index.html");
  if (web !== undefined && page === undefined) issues.push({ path: "ui/index.html", message: "missing; manifest.web needs the page" });
  if (web === undefined && page !== undefined) issues.push({ path: "ui/index.html", message: "has no manifest.web; add web or remove the page" });
  if (issues.length > 0) return result(undefined, publicPaths);

  const assembled: Record<string, unknown> = { ...manifest, id };
  if (isObject(web)) assembled.web = { ...web, html: page };
  for (const issue of validateManifest(assembled)) {
    issues.push({ path: issue.path === "web.html" ? "ui/index.html" : `manifest.${issue.path}`, message: issue.message });
  }
  return result(assembled, publicPaths);
}
