import { Validator, type OutputUnit, type Schema } from "@cfworker/json-schema";
import { manifestSchema } from "./schema.js";

export type Issue = { path: string; message: string };

const schema = manifestSchema as unknown as Schema & { $defs: Record<string, Schema & { enum?: string[] }> };
const formats = new Set(schema.$defs.format.enum);
const dateNow = "date.now";

const definitionByType = new Map<string, string>();
for (const { $ref } of (schema.$defs.node as { oneOf: { $ref: string }[] }).oneOf) {
  const name = $ref.replace("#/$defs/", "");
  const type = (schema.$defs[name] as { properties: { type: { const?: string; enum?: string[] } } }).properties.type;
  for (const value of type.enum ?? [type.const!]) definitionByType.set(value, name);
}

const shallow = structuredClone(schema);
shallow.$defs.node = { type: "object", required: ["type"], properties: { type: { type: "string" } } };
const full = new Validator(schema, "2020-12", false);
const top = new Validator(shallow, "2020-12", false);
const definitionValidator = (name: string) =>
  new Validator({ $id: schema.$id, $defs: schema.$defs, $ref: `#/$defs/${name}` } as Schema, "2020-12", false);
const dataKeyValidator = definitionValidator("dataKey");
const numericKeyValidator = definitionValidator("numericKey");
const isDataKey = (key: unknown) => dataKeyValidator.validate(key).valid;
const unknownKey = (key: string) => `unknown data key "${key}"; see "Data keys" in the miniapps skill`;
const byDefinition = new Map(
  [...new Set(definitionByType.values())].map((name) => {
    const root = { $id: shallow.$id, $defs: shallow.$defs, $ref: `#/$defs/${name}` } as Schema;
    return [name, { root, validator: new Validator(root, "2020-12", false) }];
  }),
);

function pointerToPath(pointer: string, base: string): string {
  const parts = pointer.replace(/^#\/?/, "").split("/").filter(Boolean);
  let path = base;
  for (const part of parts) {
    const key = part.replace(/~1/g, "/").replace(/~0/g, "~");
    path += /^\d+$/.test(key) ? `[${key}]` : path ? `.${key}` : key;
  }
  return path || "(manifest)";
}

function schemaAt(root: Schema, keywordLocation: string): unknown {
  let node: unknown = root;
  for (const part of keywordLocation.replace(/^#\/?/, "").split("/").filter(Boolean)) {
    if (typeof node !== "object" || node === null) return undefined;
    node = (node as Record<string, unknown>)[part];
    if (part === "$ref" && typeof node === "string") node = schemaAt(root, node);
  }
  return node;
}

const wrapperKeywords = new Set(["properties", "items", "prefixItems", "$ref", "allOf", "anyOf", "oneOf", "additionalProperties"]);

function message(root: Schema, error: OutputUnit): string {
  const value = schemaAt(root, error.keywordLocation);
  if (value === undefined && error.keyword !== "false") return error.error;
  switch (error.keyword) {
    case "false":
      return "unknown field; the format does not allow it";
    case "required":
      return `missing required field ${error.error.match(/"[^"]+"/)?.[0] ?? ""}`.trim();
    case "enum":
      return `must be one of ${(value as unknown[]).join(", ")}`;
    case "const":
      return `must be ${JSON.stringify(value)}`;
    case "pattern":
      return `must match ${value}`;
    case "type":
      return `must be ${Array.isArray(value) ? value.join(" or ") : value}`;
    default:
      return error.error.replace(/^(Instance|String|Number|Array)\s*/, "").replace(/\.$/, "");
  }
}

function schemaIssues(root: Schema, errors: OutputUnit[], base: string): Issue[] {
  const leaves = errors.filter((error) => !wrapperKeywords.has(error.keyword));
  const byPath = new Map<string, string[]>();
  for (const error of leaves.length ? leaves : errors) {
    const path = pointerToPath(error.instanceLocation, base);
    const text = leaves.length ? message(root, error) : error.error;
    const messages = byPath.get(path) ?? [];
    if (!messages.includes(text)) messages.push(text);
    byPath.set(path, messages);
  }
  const issues: Issue[] = [];
  for (const [path, messages] of byPath) {
    const alternatives = messages.filter((text) => /^must (be|match) /.test(text));
    if (alternatives.length > 1) {
      issues.push({ path, message: alternatives.join(", or ") });
      for (const text of messages) if (!alternatives.includes(text)) issues.push({ path, message: text });
    } else {
      for (const text of messages) issues.push({ path, message: text });
    }
  }
  return issues;
}

/** Template keys, or an error message, following Shared/MiniApp/TextTemplate.swift. */
export function templateKeys(text: string): string[] | string {
  const keys: string[] = [];
  for (let index = 0; index < text.length; ) {
    const character = text[index];
    if (character === "{") {
      if (text[index + 1] === "{") {
        index += 2;
        continue;
      }
      const close = text.indexOf("}", index + 1);
      if (close < 0) return "unclosed placeholder: add the closing }";
      const body = text.slice(index + 1, close);
      const colon = body.indexOf(":");
      const key = (colon < 0 ? body : body.slice(0, colon)).trim();
      if (!key || key.includes("{")) return "empty placeholder: write {key} or {key:format}";
      if (colon >= 0) {
        const format = body.slice(colon + 1).trim();
        if (!formats.has(format)) return `unknown format "${format}"; use one of ${[...formats].join(", ")}`;
      }
      keys.push(key);
      index = close + 1;
    } else if (character === "}") {
      if (text[index + 1] !== "}") return "unmatched }: write }} for a literal brace";
      index += 2;
    } else {
      index += 1;
    }
  }
  return keys;
}

function checkNode(node: unknown, path: string, declared: Set<string>, issues: Issue[]): void {
  if (typeof node !== "object" || node === null || Array.isArray(node)) {
    issues.push({ path, message: "must be a component object with a type" });
    return;
  }
  const component = node as Record<string, unknown>;
  const definition = typeof component.type === "string" ? definitionByType.get(component.type) : undefined;
  if (!definition) {
    issues.push({
      path: `${path}.type`,
      message: `unknown component type ${JSON.stringify(component.type)}; use one of ${[...definitionByType.keys()].join(", ")}`,
    });
    return;
  }
  const { root, validator } = byDefinition.get(definition)!;
  const result = validator.validate(node);
  if (!result.valid) {
    const keyFields = new Set(["value", "goal"].filter((field) => typeof component[field] === "string").map((field) => `${path}.${field}`));
    issues.push(...schemaIssues(root, result.errors, path).filter((issue) => !keyFields.has(issue.path)));
  }

  const binding = (key: string, field: string, numeric: boolean) => {
    if (!isDataKey(key)) {
      issues.push({ path: `${path}.${field}`, message: unknownKey(key) });
      return;
    }
    if (key !== dateNow && !declared.has(key)) {
      issues.push({ path: `${path}.${field}`, message: `"${key}" is missing from dataBindings` });
    }
    if (numeric && !numericKeyValidator.validate(key).valid) {
      issues.push({ path: `${path}.${field}`, message: `"${key}" is not a number` });
    }
  };
  for (const field of ["value", "goal"]) {
    if (typeof component[field] === "string") binding(component[field] as string, field, true);
  }
  if ((component.type === "text" || component.type === "gauge") && typeof component.text === "string") {
    const keys = templateKeys(component.text);
    if (typeof keys === "string") issues.push({ path: `${path}.text`, message: `invalid template: ${keys}` });
    else for (const key of keys) binding(key, "text", false);
  }
  if (Array.isArray(component.children)) {
    component.children.forEach((child, index) => checkNode(child, `${path}.children[${index}]`, declared, issues));
  }
}

/** Every problem with the manifest, each with a dotted path such as `layout.children[1].text`. */
export function validateManifest(manifest: unknown): Issue[] {
  const result = top.validate(manifest);
  let issues = result.valid ? [] : schemaIssues(shallow, result.errors, "");
  if (typeof manifest !== "object" || manifest === null || Array.isArray(manifest)) return issues;
  const bindings = (manifest as Record<string, unknown>).dataBindings;
  if (Array.isArray(bindings)) {
    const badKeys = new Map<string, string>();
    bindings.forEach((key, index) => {
      if (typeof key === "string" && !isDataKey(key)) badKeys.set(`dataBindings[${index}]`, key);
    });
    issues = issues.filter((issue) => !badKeys.has(issue.path));
    for (const [path, key] of badKeys) issues.push({ path, message: unknownKey(key) });
  }

  const { name, dataBindings, layout, widgets } = manifest as Record<string, unknown>;
  if (typeof name === "string" && name.length > 0 && /^[\p{Zs}\t]*$/u.test(name)) {
    issues.push({ path: "name", message: "must not be only whitespace" });
  }
  const declared = new Set(Array.isArray(dataBindings) ? dataBindings.filter((key) => typeof key === "string") : []);
  if (layout !== undefined) checkNode(layout, "layout", declared, issues);
  if (typeof widgets === "object" && widgets !== null) {
    for (const [family, node] of Object.entries(widgets)) checkNode(node, `widgets.${family}`, declared, issues);
  }
  if (issues.length === 0) {
    const strict = full.validate(manifest);
    if (!strict.valid) issues.push(...schemaIssues(schema, strict.errors, ""));
  }
  return issues;
}
