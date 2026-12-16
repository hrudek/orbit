import { Validator, type OutputUnit, type Schema } from "@cfworker/json-schema";
import { glyphNames, phosphorNames } from "./icons.js";
import { manifestSchema } from "./schema.js";

export type Issue = { path: string; message: string };

const encoder = new TextEncoder();
export const utf8Bytes = (text: string): number => encoder.encode(text).length;

type ManifestSchema = Schema & { $defs: Record<string, Schema & { enum?: string[] }> };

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
// Without short-circuiting, @cfworker/json-schema validates every oneOf branch of node, and stack and form both walk
// children: twice the work per level. Picking the definition by type walks each child once.
const byType = (root: ManifestSchema): ManifestSchema => {
  const copy = structuredClone(root);
  copy.$defs.node = {
    type: "object",
    required: ["type"],
    properties: { type: { enum: [...definitionByType.keys()] } },
    allOf: [...definitionByType].map(([type, name]) => ({
      if: { required: ["type"], properties: { type: { const: type } } },
      then: { $ref: `#/$defs/${name}` },
    })),
  };
  return copy;
};
const fullSchema = byType(schema);
const full = new Validator(fullSchema, "2020-12", false);
const fullQuick = new Validator(fullSchema, "2020-12", true);
const top = new Validator(shallow, "2020-12", false);
const sharedSchema = manifestSchema as unknown as ManifestSchema;
const sharedShallow = structuredClone(sharedSchema);
sharedShallow.$defs.node = shallow.$defs.node;
const sharedFullSchema = byType(sharedSchema);
const sharedFull = new Validator(sharedFullSchema, "2020-12", false);
const sharedFullQuick = new Validator(sharedFullSchema, "2020-12", true);
const sharedTop = new Validator(sharedShallow, "2020-12", false);
const definitionValidator = (name: string) =>
  new Validator({ $id: schema.$id, $defs: schema.$defs, $ref: `#/$defs/${name}` } as Schema, "2020-12", false);
const dataKeyValidator = definitionValidator("dataKey");
const numericKeyValidator = definitionValidator("numericKey");
const symbolKeys = schema.$defs.symbolKey.enum ?? [];
const iconKeys = schema.$defs.iconKey.enum ?? [];
const fillValidator = definitionValidator("fill");
const isDataKey = (key: unknown) => dataKeyValidator.validate(key).valid;
const unknownKey = (key: string) => `unknown data key "${key}"; see "Data keys" in the orbit-app skill`;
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

function stateKind(key: string, scope: Scope): "number" | "text" | undefined {
  const parts = key.split(".");
  if (parts[0] !== "state" || parts.length < 2 || parts.length > 3) return undefined;
  const kind = scope.state[parts[1]]?.kind;
  if (kind === undefined) return undefined;
  if (parts.length === 3) return parts[2] === "count" && kind === "list" ? "number" : undefined;
  return kind === "text" || kind === "list" ? "text" : "number";
}

function inputKind(component: Record<string, unknown>): InputKind | undefined {
  return component.type === "field" ? (component.kind === "number" ? "number" : "text")
    : component.type === "stepper" ? "number"
    : component.type === "toggle" ? "bool"
    : undefined;
}

function collectInputs(node: unknown, path: string, inputs: Map<string, InputKind>, issues: Issue[]): void {
  if (typeof node !== "object" || node === null || Array.isArray(node)) return;
  const component = node as Record<string, unknown>;
  const kind = inputKind(component);
  if (kind && typeof component.name === "string") {
    if (inputs.has(component.name)) issues.push({ path: `${path}.name`, message: `duplicate input name "${component.name}"` });
    else inputs.set(component.name, kind);
  }
  for (const [relative, child] of nested(component)) collectInputs(child, `${path}.${relative}`, inputs, issues);
}

function drawnInputs(node: unknown, inputs: Map<string, InputKind>): Map<string, InputKind> {
  if (typeof node !== "object" || node === null || Array.isArray(node)) return inputs;
  const component = node as Record<string, unknown>;
  const kind = inputKind(component);
  if (kind && typeof component.name === "string" && !inputs.has(component.name)) inputs.set(component.name, kind);
  if (component.type !== "switch") for (const [, child] of nested(component)) drawnInputs(child, inputs);
  return inputs;
}

function nested(component: Record<string, unknown>): [string, unknown][] {
  const found: [string, unknown][] = [];
  if (Array.isArray(component.children)) component.children.forEach((child, index) => found.push([`children[${index}]`, child]));
  if (component.type === "switch") {
    const cases = component.cases;
    if (typeof cases === "object" && cases !== null && !Array.isArray(cases)) {
      for (const name of Object.keys(cases).sort()) found.push([`cases.${name}`, (cases as Record<string, unknown>)[name]]);
    }
    if ("default" in component) found.push(["default", component.default]);
  }
  return found;
}

const treeLimits = { depth: 12, nodes: 400 };
const limitedTypes = new Set(["icon", "shape", "switch"]);

/** A tree over the limits. Unless `always`, only a tree with an icon, shape or switch is limited, as older trees never were. */
export function oversized(root: unknown, path: string, always = false): Issue | undefined {
  const pending: [unknown, string, number][] = [[root, path, 1]];
  let nodes = 0;
  let limited = always;
  let issue: Issue | undefined;
  while (pending.length) {
    const [node, at, depth] = pending.pop()!;
    if (typeof node !== "object" || node === null || Array.isArray(node)) continue;
    limited ||= limitedTypes.has((node as Record<string, unknown>).type as string);
    if (depth > treeLimits.depth) issue ??= { path: at, message: `nests deeper than ${treeLimits.depth} levels; flatten the layout` };
    else if (++nodes > treeLimits.nodes) issue ??= { path, message: `has more than ${treeLimits.nodes} components` };
    if (issue && limited) return issue;
    for (const [relative, child] of nested(node as Record<string, unknown>)) pending.push([child, `${at}.${relative}`, depth + 1]);
  }
  return undefined;
}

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
    const declared = (schema.$defs[definition] as { properties?: Record<string, unknown> }).properties ?? {};
    const keyFields = new Set(["value", "goal"].filter((field) => field in declared && typeof component[field] === "string").map((field) => `${path}.${field}`));
    if (component.type === "icon" && typeof component.name === "string" && /[{}]/.test(component.name)) keyFields.add(`${path}.name`);
    issues.push(...schemaIssues(root, result.errors, path).filter((issue) => !keyFields.has(issue.path)));
  }

  const frame = component.frame as Record<string, unknown> | undefined;
  for (const axis of ["Width", "Height"]) {
    const [minimum, maximum] = [frame?.[`min${axis}`], frame?.[`max${axis}`]];
    if (typeof minimum === "number" && typeof maximum === "number" && minimum > maximum) {
      issues.push({ path: `${path}.frame.min${axis}`, message: `must not be above max${axis}` });
    }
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
    if (typeof component[field] !== "string") continue;
    const key = component[field] as string;
    if (component.type !== "switch") binding(key, field, true);
    else if (/[{}]/.test(key)) issues.push({ path: `${path}.value`, message: "a data key or state.<name> without braces, e.g. weather.condition" });
    else binding(key, field, false);
  }
  const templateFields = component.type === "text" || component.type === "gauge" ? ["text"] : ["title", "subtitle"];
  for (const field of templateFields) {
    if (typeof component[field] !== "string") continue;
    const keys = templateKeys(component[field] as string);
    if (typeof keys === "string") issues.push({ path: `${path}.${field}`, message: `invalid template: ${keys}` });
    else for (const key of keys) binding(key, field, false);
  }
  const key = component.type === "symbol" && typeof component.name === "string" ? /^\{([^{}:]+)\}$/.exec(component.name)?.[1] : undefined;
  if (key !== undefined) {
    if (symbolKeys.includes(key)) binding(key, "name", false);
    else if (!key.startsWith("state.") && !isDataKey(key)) issues.push({ path: `${path}.name`, message: unknownKey(key) });
    else issues.push({ path: `${path}.name`, message: `"${key}" does not hold an SF Symbol name; use a symbol key such as ${symbolKeys.slice(0, 3).join(", ")}` });
  }
  if (component.type === "icon") checkIcon(component, path, binding, issues);
  if ((component.type === "stepper" || component.type === "toggle") && typeof component.state === "string") {
    const wanted = component.type === "stepper" ? "number" : "flag";
    const kind = scope.state[component.state]?.kind;
    if (kind === undefined) issues.push({ path: `${path}.state`, message: `"${component.state}" is not declared in state` });
    else if (kind !== wanted) issues.push({ path: `${path}.state`, message: `"${component.state}" is a ${kind} state, not ${wanted}` });
  }
  if (Array.isArray(component.actions)) {
    component.actions.forEach((invocation, index) => checkInvocation(invocation, `${path}.actions[${index}]`, scope, issues));
  }
  for (const [relative, child] of nested(component)) {
    const inner = component.type === "switch" ? { ...scope, inputs: drawnInputs(child, new Map(scope.inputs)) } : scope;
    checkNode(child, `${path}.${relative}`, inner, issues, interactive);
  }
}

function checkIcon(component: Record<string, unknown>, path: string, binding: (key: string, field: string, numeric: boolean) => void, issues: Issue[]): void {
  const known = (name: string, field: string) => {
    if (phosphorNames.has(name) || glyphNames.has(name)) return true;
    issues.push({ path: `${path}.${field}`, message: `unknown icon "${name}"; see docs/icons/icons.json` });
    return false;
  };
  const { name, fallback } = component;
  if (typeof name === "string" && /[{}]/.test(name)) {
    const key = /^\{([^{}:]+)\}$/.exec(name)?.[1];
    if (key === undefined) issues.push({ path: `${path}.name`, message: "a dynamic icon name is exactly one {key}, e.g. {weather.icon}" });
    else if (iconKeys.includes(key)) binding(key, "name", false);
    else if (!key.startsWith("state.") && !isDataKey(key)) issues.push({ path: `${path}.name`, message: unknownKey(key) });
    else issues.push({ path: `${path}.name`, message: `"${key}" does not hold an icon name${iconKeys.length ? `; use an icon key such as ${iconKeys.slice(0, 3).join(", ")}` : ""}` });
  } else if (typeof name === "string" && name) {
    known(name, "name");
  }
  if (typeof fallback === "string" && fallback && !/[{}]/.test(fallback)) known(fallback, "fallback");
}

export const maxWebHtmlBytes = 262144;
const webActionCategories = new Set(["health", "calendar", "reminders"]);

export function hasDocumentTag(html: string): boolean {
  return /<(html|body)[\s/>]/i.test(html.replace(/<!--[\s\S]*?(-->|$)/g, ""));
}

function checkWeb(web: unknown, issues: Issue[]): void {
  if (typeof web !== "object" || web === null) return;
  const { html, actions } = web as { html?: unknown; actions?: unknown };
  if (typeof html === "string" && html.length > 0) {
    const bytes = utf8Bytes(html);
    if (bytes > maxWebHtmlBytes) issues.push({ path: "web.html", message: `${Math.floor(bytes / 1024)} KB, at most ${maxWebHtmlBytes / 1024} KB` });
    if (!hasDocumentTag(html)) issues.push({ path: "web.html", message: "must be an HTML document with <html> or <body>" });
  }
  if (!Array.isArray(actions)) return;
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

// A wallpaper background replaces the schema's issues for widgets.background, whose anyOf would report every
// alternative of a fill too.
function wallpaperIssues(background: unknown): Issue[] | undefined {
  if (typeof background !== "object" || background === null || !("wallpaper" in background)) return undefined;
  const path = "widgets.background";
  const issues: Issue[] = [];
  const { wallpaper, dim, fallback, ...rest } = background as Record<string, unknown>;
  if (wallpaper !== true) issues.push({ path: `${path}.wallpaper`, message: "must be true" });
  if (dim !== undefined && (typeof dim !== "number" || dim < 0 || dim > 0.6)) {
    issues.push({ path: `${path}.dim`, message: "must be a number from 0 to 0.6" });
  }
  if (fallback !== undefined && !fillValidator.validate(fallback).valid) {
    issues.push({ path: `${path}.fallback`, message: "must be a fill: a color (name or #RRGGBB) or { colors: [2 to 4 colors], direction }" });
  }
  for (const field of Object.keys(rest)) issues.push({ path: `${path}.${field}`, message: "unknown field; the format does not allow it" });
  return issues;
}

// Orbit's JSON parser (Foundation's JSONDecoder) rejects a document nested deeper than this.
const maxJSONDepth = 512;

/** The first component tree nested deeper than Orbit can read; its path ends at the tree, not inside it. */
export function tooDeep(value: unknown): Issue | undefined {
  const pending: [unknown, string, number, boolean][] = [[value, "", 1, false]];
  while (pending.length) {
    const [item, path, depth, inTree] = pending.pop()!;
    if (typeof item !== "object" || item === null) continue;
    if (depth > maxJSONDepth) return { path: path || "(manifest)", message: `nests deeper than ${maxJSONDepth} JSON levels, more than Orbit can read; flatten the layout` };
    const tree = inTree || typeof (item as Record<string, unknown>).type === "string";
    const at = (suffix: string) => (tree ? path : path + suffix);
    if (Array.isArray(item)) item.forEach((child, index) => pending.push([child, at(`[${index}]`), depth + 1, tree]));
    else for (const [key, child] of Object.entries(item)) pending.push([child, at(path ? `.${key}` : key), depth + 1, tree]);
  }
  return undefined;
}

// The schema pass recurses per level; a tree over the limits was already checked node by node, so a stand-in replaces it.
function withinTreeLimits(manifest: Record<string, unknown>): Record<string, unknown> {
  const standIn = (tree: unknown) => (oversized(tree, "", true) ? { type: "spacer" } : tree);
  const { layout, widgets } = manifest;
  const copy = { ...manifest };
  if (layout !== undefined) copy.layout = standIn(layout);
  if (typeof widgets === "object" && widgets !== null && !Array.isArray(widgets)) {
    copy.widgets = Object.fromEntries(Object.entries(widgets).map(([family, tree]) => [family, family === "background" ? tree : standIn(tree)]));
  }
  return copy;
}

export function validateManifest(manifest: unknown): Issue[] {
  const deep = tooDeep(manifest);
  if (deep) return [deep];
  const web = typeof manifest === "object" && manifest !== null && (manifest as Record<string, unknown>).formatVersion === 2;
  const result = (web ? sharedTop : top).validate(manifest);
  let issues = result.valid ? [] : schemaIssues(web ? sharedShallow : shallow, result.errors, "");
  const record = manifest as Record<string, unknown>;
  if (web && record.web === undefined && record.layout !== undefined) {
    issues = [{ path: "web", message: 'missing required field "web" (a widget-only item has no layout)' }, ...issues.filter((issue) => !issue.message.startsWith("Instance does not match") && !issue.message.includes("dependency"))];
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
  const fits = (node: unknown, path: string) => {
    const issue = oversized(node, path);
    if (issue) issues.push(issue);
    return !issue;
  };
  if (layout !== undefined && fits(layout, "layout")) {
    collectInputs(layout, "layout", new Map(), issues);
    drawnInputs(layout, scope.inputs);
    checkNode(layout, "layout", scope, issues);
  }
  if (typeof widgets === "object" && widgets !== null) {
    const families = Object.entries(widgets).filter(([family]) => family !== "background");
    for (const [family, node] of families) if (fits(node, `widgets.${family}`)) checkNode(node, `widgets.${family}`, scope, issues, false);
    if (web && record.web === undefined && record.layout === undefined && families.length === 0 && "background" in widgets) {
      issues.push({ path: "widgets", message: "a widget-only manifest needs at least one widget family" });
    }
    const wallpaper = wallpaperIssues((widgets as Record<string, unknown>).background);
    if (wallpaper) {
      issues = issues.filter((issue) => issue.path !== "widgets.background" && !issue.path.startsWith("widgets.background."));
      issues.push(...wallpaper);
    }
  }
  const checked = withinTreeLimits(record);
  if (issues.length === 0 && !(web ? sharedFullQuick : fullQuick).validate(checked).valid) {
    const strict = (web ? sharedFull : full).validate(checked);
    if (!strict.valid) issues.push(...schemaIssues(web ? sharedFullSchema : fullSchema, strict.errors, ""));
  }
  return issues;
}
