import "./preview-catalog.mjs";
import { existsSync, readdirSync, readFileSync } from "node:fs";
import { dirname, join, relative } from "node:path";
import { fileURLToPath } from "node:url";

// The deploy set is index.ts and every local module it imports, the license files beside them, the
// README, migrations, skills and the docs/examples widget recipes as the orbit-app skill's recipes/<name>.json.
// Following imports keeps new modules from being left out.
const root = fileURLToPath(new URL("..", import.meta.url));
const walk = (path) =>
  readdirSync(path, { withFileTypes: true }).flatMap((entry) =>
    entry.isDirectory() ? walk(join(path, entry.name)) : [join(path, entry.name)],
  );
const modules = new Set();
const pending = [join(root, "index.ts")];
while (pending.length) {
  const file = pending.pop();
  if (modules.has(file)) continue;
  if (!existsSync(file)) throw new Error(`${relative(root, file)} is imported but missing`);
  modules.add(file);
  if (!file.endsWith(".ts")) continue;
  for (const [, specifier] of readFileSync(file, "utf8").matchAll(/(?:from|import)\s+"(\.{1,2}\/[^"]+)"/g)) {
    pending.push(join(dirname(file), specifier.replace(/\.js$/, ".ts")));
  }
}
const licenses = [...new Set([...modules].map(dirname))]
  .flatMap((dir) => readdirSync(dir).filter((name) => /LICENSE/.test(name)).map((name) => join(dir, name)));
const paths = [...modules, ...licenses, join(root, "README.md"), ...walk(join(root, "migrations")), ...walk(join(root, "skills"))];
const examples = join(root, "../../docs/examples");
function asRecipe(text, name) {
  const id = /^  "id": "[^"]*",\n/m;
  if (!id.test(text)) throw new Error(`docs/examples/${name} has no top-level id line`);
  return text.replace(id, "");
}
const recipes = readdirSync(examples).filter((name) => name.endsWith(".miniapp.json")).map((name) => ({
  path: `skills/orbit-app/recipes/${name.replace(/\.miniapp\.json$/, ".json")}`,
  content: asRecipe(readFileSync(join(examples, name), "utf8"), name),
}));
const files = [...new Set(paths)]
  .map((path) => ({ path: relative(root, path), content: readFileSync(path, "utf8") }))
  .concat(recipes)
  .sort((a, b) => a.path.localeCompare(b.path));
const duplicate = files.find((file, i) => i > 0 && files[i - 1].path === file.path);
if (duplicate) throw new Error(`${duplicate.path} is in the deploy set twice`);
const pkg = JSON.parse(readFileSync(join(root, "package.json"), "utf8"));
delete pkg.devDependencies;
delete pkg.scripts;
files.push({ path: "package.json", content: `${JSON.stringify(pkg, null, 2)}\n` });
process.stdout.write(JSON.stringify(files));
