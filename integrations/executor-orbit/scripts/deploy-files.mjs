// Prints the app's deployable files as JSON [{ path, content }] for Executor's appManagement
// commit or deploy. Leaves out tests, scripts and dev dependencies.
import { readdirSync, readFileSync } from "node:fs";
import { join, relative } from "node:path";
import { fileURLToPath } from "node:url";

const root = fileURLToPath(new URL("..", import.meta.url));
const include = ["index.ts", "design.ts", "package.ts", "validate.ts", "revision.ts", "schema.ts", "README.md", "migrations", "skills"];
const walk = (path) =>
  readdirSync(path, { withFileTypes: true }).flatMap((entry) =>
    entry.isDirectory() ? walk(join(path, entry.name)) : [join(path, entry.name)],
  );
const files = include
  .flatMap((path) => (path.includes(".") ? [join(root, path)] : walk(join(root, path))))
  .map((path) => ({ path: relative(root, path), content: readFileSync(path, "utf8") }));
const pkg = JSON.parse(readFileSync(join(root, "package.json"), "utf8"));
delete pkg.devDependencies;
delete pkg.scripts;
files.push({ path: "package.json", content: `${JSON.stringify(pkg, null, 2)}\n` });
process.stdout.write(JSON.stringify(files));
