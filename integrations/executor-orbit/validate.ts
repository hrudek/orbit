import { Validator, type OutputUnit, type Schema } from "@cfworker/json-schema";
import { utf8Bytes } from "./revision.js";
import { manifestSchema } from "./schema.js";

export type Issue = { path: string; message: string };

type ManifestSchema = Schema & { $defs: Record<string, Schema & { enum?: string[] }> };

/**
 * The shared schema covers formatVersion 1 and 2. Every manifest that is not formatVersion 2 validates against
 * the version 1 projection: no `web`, no if/then/else, formatVersion 1 and `layout` required, so version 1
 * issues stay exactly as they were. Same projection as MiniAppPrompt.versionOne in the iOS app.
 */
export function versionOne(shared: unknown): ManifestSchema {
  const root = structuredClone(shared) as Record<string, any>;
  delete root.if;
  delete root.then;
  delete root.else;
  delete root.properties.web;
  delete root.$defs.web;
  root.properties.formatVersion = { const: 1 };
  if (!root.required.includes("layout")) {
    const widgets = root.required.indexOf("widgets");
    root.required.splice(widgets < 0 ? root.required.length : widgets, 0, "layout");
  }
  return root as ManifestSchema;
}

const schema = versionOne(manifestSchema);

const htmlSpace = new Set([0x09, 0x0a, 0x0c, 0x0d, 0x20]);
const [lt, gt, slash, equals, quote, apostrophe] = [..."<>/=\"'"].map((c) => c.charCodeAt(0));
// Same rule and tokenizer as MiniAppValidator.externalResources in the iOS app.
const blockedTags = ["script", "link", "base", "iframe", "object", "embed"];

/** The attribute names of a start tag whose name ends at `index`, following HTML's tokenizer states. */
function attributeNames(bytes: Uint8Array, index: number): string[] {
  type State = "beforeName" | "name" | "afterName" | "beforeValue" | "quoted" | "unquoted";
  let state: State = "beforeName";
  let quoteByte = 0;
  let name: number[] = [];
  const names: string[] = [];
  const decode = (codes: number[]) => new TextDecoder().decode(new Uint8Array(codes));
  while (index < bytes.length) {
    const byte = bytes[index++];
    switch (state) {
      case "beforeName":
        if (byte === gt) return names;
        if (!htmlSpace.has(byte) && byte !== slash) {
          name = [byte];
          state = "name";
        }
        break;
      case "name":
        if (byte === gt) return [...names, decode(name)];
        if (htmlSpace.has(byte) || byte === slash || byte === equals) {
          names.push(decode(name));
          state = byte === equals ? "beforeValue" : byte === slash ? "beforeName" : "afterName";
        } else {
          name.push(byte);
        }
        break;
      case "afterName":
        if (byte === gt) return names;
        if (byte === equals) state = "beforeValue";
        else if (byte === slash) state = "beforeName";
        else if (!htmlSpace.has(byte)) {
          name = [byte];
          state = "name";
        }
        break;
      case "beforeValue":
        if (byte === gt) return names;
        if (byte === quote || byte === apostrophe) {
          quoteByte = byte;
          state = "quoted";
        } else if (!htmlSpace.has(byte)) state = "unquoted";
        break;
      case "quoted":
        if (byte === quoteByte) state = "beforeName";
        break;
      case "unquoted":
        if (byte === gt) return names;
        if (htmlSpace.has(byte)) state = "beforeName";
        break;
    }
  }
  return names;
}

/**
 * Tags that load or point at something outside the page: `<script src>`, `<link href>`, and any `<base>`, `<iframe>`,
 * `<object>` or `<embed>`. Scans every `<` of the document, comments and script text included.
 */
export function externalResources(html: string): string[] {
  const bytes = new TextEncoder().encode(html).map((byte) => (byte >= 0x41 && byte <= 0x5a ? byte | 0x20 : byte));
  const found: string[] = [];
  for (let start = 0; start < bytes.length; start++) {
    if (bytes[start] !== lt) continue;
    for (const tag of blockedTags) {
      const end = start + 1 + tag.length;
      if (![...tag].every((c, i) => bytes[start + 1 + i] === c.charCodeAt(0))) continue;
      if (end < bytes.length && !htmlSpace.has(bytes[end]) && bytes[end] !== slash && bytes[end] !== gt) continue;
      if (tag === "script") {
        if (attributeNames(bytes, end).includes("src")) found.push("<script src>");
      } else if (tag === "link") {
        if (attributeNames(bytes, end).includes("href")) found.push("<link href>");
      } else {
        found.push(`<${tag}>`);
      }
    }
  }
  return found;
}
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
// formatVersion 2 is checked against the shared schema itself (components are the same definitions).
const sharedSchema = manifestSchema as unknown as ManifestSchema;
const sharedShallow = structuredClone(sharedSchema);
sharedShallow.$defs.node = shallow.$defs.node;
const sharedFull = new Validator(sharedSchema, "2020-12", false);
const sharedTop = new Validator(sharedShallow, "2020-12", false);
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

const wrapperKeywords = new Set(["if", "then", "else", "not", "properties", "items", "prefixItems", "$ref", "allOf", "anyOf", "oneOf", "additionalProperties"]);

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

type InputKind = "text" | "number" | "bool";
type Scope = { declared: Set<string>; state: Record<string, { kind?: unknown }>; inputs: Map<string, InputKind> };
type ParamSchema = { enum?: string[]; $ref?: string; $comment?: string; anyOf?: { type?: string }[] };

const interactiveTypes = new Set(["button", "quickLog", "stepper", "toggle", "field", "form"]);
const namePattern = /^[a-z][A-Za-z0-9]{0,31}$/;
const invocationDefinition = schema.$defs.invocation as unknown as {
  allOf: { if: { properties: { action: { const: string } } }; then: { properties: { params: { properties: Record<string, ParamSchema> } } } }[];
};
const paramSchemas = new Map(invocationDefinition.allOf.map((branch) => [branch.if.properties.action.const, branch.then.properties.params.properties]));

function paramKind(param: ParamSchema): "number" | "text" | "bool" | "choice" | "state" {
  if (param.enum) return "choice";
  if (param.$ref?.endsWith("/stateName")) return "state";
  const type = param.anyOf?.[0]?.type;
  return type === "number" ? "number" : type === "boolean" ? "bool" : "text";
}

/** The kind a `state.<name>` or `state.<name>.count` key reads as, or undefined when it is not declared. */
function stateKind(key: string, scope: Scope): "number" | "text" | undefined {
  const parts = key.split(".");
  if (parts[0] !== "state" || parts.length < 2 || parts.length > 3) return undefined;
  const kind = scope.state[parts[1]]?.kind;
  if (kind === undefined) return undefined;
  if (parts.length === 3) return parts[2] === "count" && kind === "list" ? "number" : undefined;
  return kind === "text" || kind === "list" ? "text" : "number";
}

function collectInputs(node: unknown, path: string, inputs: Map<string, InputKind>, issues: Issue[]): void {
  if (typeof node !== "object" || node === null || Array.isArray(node)) return;
  const component = node as Record<string, unknown>;
  const kind: InputKind | undefined =
    component.type === "field" ? (component.kind === "number" ? "number" : "text")
    : component.type === "stepper" ? "number"
    : component.type === "toggle" ? "bool"
    : undefined;
  if (kind && typeof component.name === "string") {
    if (inputs.has(component.name)) issues.push({ path: `${path}.name`, message: `duplicate input name "${component.name}"` });
    else inputs.set(component.name, kind);
  }
  if (Array.isArray(component.children)) {
    component.children.forEach((child, index) => collectInputs(child, `${path}.children[${index}]`, inputs, issues));
  }
}

/** What the schema cannot see in an invocation: inputs, data keys and state names it refers to. */
function checkInvocation(invocation: unknown, path: string, scope: Scope, issues: Issue[]): void {
  if (typeof invocation !== "object" || invocation === null) return;
  const { action, params } = invocation as { action?: unknown; params?: unknown };
  const specs = typeof action === "string" ? paramSchemas.get(action) : undefined;
  if (!specs || typeof params !== "object" || params === null) return;
  for (const [name, value] of Object.entries(params as Record<string, unknown>)) {
    const spec = specs[name];
    if (!spec) continue;
    const kind = paramKind(spec);
    const field = `${path}.params.${name}`;
    if (kind === "state" && typeof value === "string") {
      const declared = scope.state[value]?.kind;
      const allowed = (spec.$comment ?? "").replace("stateKinds:", "").split(",").map((entry) => entry.trim());
      if (declared === undefined) issues.push({ path: field, message: `"${value}" is not declared in state` });
      else if (!allowed.includes(String(declared))) issues.push({ path: field, message: `state "${value}" is a ${declared}, not ${allowed.join(" or ")}` });
      continue;
    }
    if (typeof value !== "object" || value === null) continue;
    const reference = value as { input?: unknown; data?: unknown };
    if (typeof reference.input === "string") {
      const input = scope.inputs.get(reference.input);
      if (!input) issues.push({ path: field, message: `no field, stepper or toggle named "${reference.input}"` });
      else if (!(kind === input || (kind === "text" && input === "number"))) {
        issues.push({ path: field, message: `input "${reference.input}" holds ${input}, not ${kind}` });
      }
    } else if (typeof reference.data === "string") {
      const key = reference.data;
      let held: "number" | "text" | undefined;
      if (key.startsWith("state.")) {
        held = stateKind(key, scope);
        if (!held) issues.push({ path: field, message: `"${key}" is not declared in state` });
      } else if (!isDataKey(key)) {
        issues.push({ path: field, message: unknownKey(key) });
      } else {
        if (key !== dateNow && !scope.declared.has(key)) issues.push({ path: field, message: `"${key}" is missing from dataBindings` });
        held = numericKeyValidator.validate(key).valid ? "number" : "text";
      }
      if (held && !(kind === held || (kind === "text" && held === "number"))) {
        issues.push({ path: field, message: `"${key}" holds ${held}, which ${name} (${kind}) cannot take` });
      }
    }
  }
}

function checkNode(node: unknown, path: string, scope: Scope, issues: Issue[], interactive = true): void {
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
  if (!interactive && interactiveTypes.has(component.type as string)) {
    issues.push({ path: `${path}.type`, message: `"${component.type}" only works in layout; widgets are read-only` });
    return;
  }
  const { root, validator } = byDefinition.get(definition)!;
  const result = validator.validate(node);
  if (!result.valid) {
    const keyFields = new Set(["value", "goal"].filter((field) => typeof component[field] === "string").map((field) => `${path}.${field}`));
    issues.push(...schemaIssues(root, result.errors, path).filter((issue) => !keyFields.has(issue.path)));
  }

  const declared = scope.declared;
  const binding = (key: string, field: string, numeric: boolean) => {
    if (key.startsWith("state.")) {
      const kind = stateKind(key, scope);
      if (!kind) issues.push({ path: `${path}.${field}`, message: `"${key}" is not declared in state` });
      else if (numeric && kind !== "number") issues.push({ path: `${path}.${field}`, message: `"${key}" is not a number` });
      return;
    }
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
  const templateFields = component.type === "text" || component.type === "gauge" ? ["text"] : ["title", "subtitle"];
  for (const field of templateFields) {
    if (typeof component[field] !== "string") continue;
    const keys = templateKeys(component[field] as string);
    if (typeof keys === "string") issues.push({ path: `${path}.${field}`, message: `invalid template: ${keys}` });
    else for (const key of keys) binding(key, field, false);
  }
  if ((component.type === "stepper" || component.type === "toggle") && typeof component.state === "string") {
    const wanted = component.type === "stepper" ? "number" : "flag";
    const kind = scope.state[component.state]?.kind;
    if (kind === undefined) issues.push({ path: `${path}.state`, message: `"${component.state}" is not declared in state` });
    else if (kind !== wanted) issues.push({ path: `${path}.state`, message: `"${component.state}" is a ${kind} state, not ${wanted}` });
  }
  if (Array.isArray(component.actions)) {
    component.actions.forEach((invocation, index) => checkInvocation(invocation, `${path}.actions[${index}]`, scope, issues));
  }
  if (Array.isArray(component.children)) {
    component.children.forEach((child, index) => checkNode(child, `${path}.children[${index}]`, scope, issues, interactive));
  }
}

export const maxWebHtmlBytes = 262144;
const webActionCategories = new Set(["health", "calendar", "reminders"]);

/** What the schema cannot see in `web`: size in bytes, a document shape, no external files, and catalog actions. */
function checkWeb(web: unknown, issues: Issue[]): void {
  if (typeof web !== "object" || web === null) return;
  const { html, actions } = web as { html?: unknown; actions?: unknown };
  if (typeof html === "string" && html.length > 0) {
    const bytes = utf8Bytes(html);
    if (bytes > maxWebHtmlBytes) issues.push({ path: "web.html", message: `${Math.floor(bytes / 1024)} KB, at most ${maxWebHtmlBytes / 1024} KB` });
    if (!/<(html|body)/i.test(html)) issues.push({ path: "web.html", message: "must be an HTML document with <html> or <body>" });
    for (const tag of externalResources(html)) {
      issues.push({ path: "web.html", message: `${tag} loads a file: inline scripts and styles, Orbit blocks the network` });
    }
  }
  if (!Array.isArray(actions)) return;
  // The schema reports duplicates on the whole list; point at the repeated entry instead.
  for (let at = issues.length - 1; at >= 0; at--) if (issues[at].path === "web.actions" && issues[at].message.startsWith("Duplicate items")) issues.splice(at, 1);
  actions.forEach((id, index) => {
    if (typeof id !== "string") return;
    const path = `web.actions[${index}]`;
    if (!paramSchemas.has(id)) issues.push({ path, message: `unknown action "${id}"` });
    else if (!webActionCategories.has(id.split(".")[0])) {
      issues.push({ path, message: `${id} is not available to web apps (only health, calendar and reminders actions)` });
    } else if (actions.indexOf(id) < index) issues.push({ path, message: `duplicate action "${id}"` });
  });
}

/** Every problem with the manifest, each with a dotted path such as `layout.children[1].text`. */
export function validateManifest(manifest: unknown): Issue[] {
  const web = typeof manifest === "object" && manifest !== null && (manifest as Record<string, unknown>).formatVersion === 2;
  const result = (web ? sharedTop : top).validate(manifest);
  let issues = result.valid ? [] : schemaIssues(web ? sharedShallow : shallow, result.errors, "");
  if (web && (manifest as Record<string, unknown>).web === undefined) {
    issues = [{ path: "web", message: 'missing required field "web"' }, ...issues.filter((issue) => !issue.message.startsWith("Instance does not match"))];
  }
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

  const { name, dataBindings, state, layout, widgets } = manifest as Record<string, unknown>;
  if (typeof name === "string" && name.length > 0 && /^[\p{Zs}\t]*$/u.test(name)) {
    issues.push({ path: "name", message: "must not be only whitespace" });
  }
  const scope: Scope = {
    declared: new Set(Array.isArray(dataBindings) ? dataBindings.filter((key) => typeof key === "string") : []),
    state: typeof state === "object" && state !== null && !Array.isArray(state) ? (state as Scope["state"]) : {},
    inputs: new Map(),
  };
  for (const [stateName, spec] of Object.entries(scope.state)) {
    if (typeof spec !== "object" || spec === null || !namePattern.test(stateName)) continue;
    const { kind, initial, min, max } = spec as Record<string, unknown>;
    const fits = initial === undefined || (kind === "number" && typeof initial === "number") || (kind === "text" && typeof initial === "string") ||
      (kind === "flag" && typeof initial === "boolean");
    if (!fits) issues.push({ path: `state.${stateName}.initial`, message: `does not fit kind ${kind}${kind === "list" ? " (lists start empty)" : ""}` });
    if (kind !== "number" && (min !== undefined || max !== undefined)) issues.push({ path: `state.${stateName}`, message: "min and max are for number state only" });
    if (typeof min === "number" && typeof max === "number" && min > max) issues.push({ path: `state.${stateName}`, message: "min must not be above max" });
  }
  checkWeb((manifest as Record<string, unknown>).web, issues);
  if (layout !== undefined) {
    collectInputs(layout, "layout", scope.inputs, issues);
    checkNode(layout, "layout", scope, issues);
  }
  if (typeof widgets === "object" && widgets !== null) {
    for (const [family, node] of Object.entries(widgets)) checkNode(node, `widgets.${family}`, scope, issues, false);
  }
  if (issues.length === 0) {
    const strict = (web ? sharedFull : full).validate(manifest);
    if (!strict.valid) issues.push(...schemaIssues(web ? sharedSchema : schema, strict.errors, ""));
  }
  return issues;
}
