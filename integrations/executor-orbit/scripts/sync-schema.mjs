// Writes schema.ts from docs/miniapp.schema.json, the one source of the manifest contract.
// `node scripts/sync-schema.mjs --check` fails when schema.ts is out of date.
import { readFileSync, writeFileSync } from "node:fs";
import { fileURLToPath } from "node:url";

const source = fileURLToPath(new URL("../../../docs/miniapp.schema.json", import.meta.url));
const target = fileURLToPath(new URL("../schema.ts", import.meta.url));
const schema = JSON.parse(readFileSync(source, "utf8"));
const generated =
  "// Generated from docs/miniapp.schema.json by scripts/sync-schema.mjs. Do not edit.\n" +
  `export const manifestSchema = ${JSON.stringify(schema, null, 2)} as const;\n`;

if (process.argv.includes("--check")) {
  let current = "";
  try {
    current = readFileSync(target, "utf8");
  } catch {}
  if (current !== generated) {
    console.error("integrations/executor-orbit/schema.ts is out of date: run node integrations/executor-orbit/scripts/sync-schema.mjs");
    process.exit(1);
  }
} else {
  writeFileSync(target, generated);
}
