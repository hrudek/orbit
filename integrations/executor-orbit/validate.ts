import { Validator, type OutputUnit, type Schema } from "@cfworker/json-schema";
import { check as checkExpression, isColor, parse, parseTemplate, resultTexts, ExpressionError, type Type } from "./expression.js";
import { glyphNames, phosphorNames } from "./icons.js";
import { binding as catalogBinding } from "./preview/data.js";
import { queryIssues, queryType } from "./queries.js";
import { manifestSchema } from "./schema.js";

/** The fields of `widgets` that are not a widget family. */
export const widgetOptions = new Set(["background", "tapToggle"]);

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
const sharedSchema = structuredClone(manifestSchema) as unknown as ManifestSchema;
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
const isDataKey = (key: unknown) => dataKeyValidator.validate(key).valid;
const unknownKey = (key: string) => `unknown data key "${key}"; see "Data keys" in the orbit-app skill`;
const byDefinition = new Map(
  [...new Set(definitionByType.values())].map((name) => {
    const root = { $id: shallow.$id, $defs: shallow.$defs, $ref: `#/$defs/${name}` } as Schema;
    return [name, { root, validator: new Validator(root, "2020-12", false) }];
  }),
);

/** What is wrong with a field that needs `wanted` and gets an expression with these result types: nothing when one of them fits or is unknown. */
function unfit(types: Type[], wanted: Type, noun: string): string[] {
  if (types.some((type) => type === wanted || type === "any")) return [];
  if (!types.length) return [`must compute ${noun}, but no branch has a value`];
  return types.map((type) => `must compute ${noun}, not ${type === "bool" ? "true or false" : type}`);
}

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

type InputKind = "text" | "number" | "bool";
type Scope = {
  declared: Set<string>; state: Record<string, { kind?: unknown }>; queries: Record<string, unknown>; inputs: Map<string, InputKind>; allInputs: Map<string, InputKind>;
  /** The inputs of the children of the component being checked, by their `when`: siblings with the same `when` are drawn together. */
  siblingInputs?: Map<string, Map<string, InputKind>>;
  inRepeat?: boolean;
};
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

const declaredKind = (scope: Scope, name: string) => (Object.hasOwn(scope.state, name) ? scope.state[name]?.kind : undefined);

function stateKind(key: string, scope: Scope): "number" | "text" | undefined {
  const parts = key.split(".");
  if (parts[0] !== "state" || parts.length < 2 || parts.length > 3) return undefined;
  const kind = declaredKind(scope, parts[1]);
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

/** Adds the inputs drawn whenever `node` is: not those in a switch case or under a `when` inside it. */
function drawnInputs(node: unknown, inputs: Map<string, InputKind>): Map<string, InputKind> {
  if (typeof node !== "object" || node === null || Array.isArray(node)) return inputs;
  const component = node as Record<string, unknown>;
  const kind = inputKind(component);
  if (kind && typeof component.name === "string" && !inputs.has(component.name)) inputs.set(component.name, kind);
  if (component.type === "switch") return inputs;
  for (const [, child] of nested(component)) {
    if (typeof (child as { when?: unknown } | null)?.when !== "string") drawnInputs(child, inputs);
  }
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
    if ("missing" in component) found.push(["missing", component.missing]);
  }
  if (component.type === "repeat" && "item" in component) found.push(["item", component.item]);
  return found;
}

/** The most cells a repeat can draw (a grid fills its last row with hidden cells; 60 items when computed) and its grid rows. */
function maximumLayout(component: Record<string, unknown>) {
  const items = typeof component.count === "number" ? Math.max(0, Math.min(60, Math.floor(component.count))) : 60;
  if (typeof component.columns !== "number" || !Number.isInteger(component.columns) || component.columns < 1) return { cells: items, rows: 0 };
  const columns = Math.min(60, component.columns);
  const rows = Math.ceil(items / columns);
  return { cells: rows * columns, rows };
}

const treeLimits = { depth: 12, nodes: 400 };
const limitedTypes = new Set(["icon", "shape", "segmentedBar", "switch", "repeat"]);

/**
 * A tree over the limits. Unless `always`, only a tree with an icon, shape, segmented bar, switch or repeat is limited, as
 * older trees never were. A repeat's item counts once per cell it can draw; a grid's rows count too and add a level.
 */
export function oversized(root: unknown, path: string, always = false): Issue | undefined {
  const pending: [unknown, string, number, number][] = [[root, path, 1, 1]];
  let nodes = 0;
  let limited = always;
  let issue: Issue | undefined;
  while (pending.length) {
    const [node, at, depth, copies] = pending.pop()!;
    if (typeof node !== "object" || node === null || Array.isArray(node)) continue;
    const component = node as Record<string, unknown>;
    limited ||= limitedTypes.has(component.type as string);
    let inner = copies, level = depth + 1;
    if (depth > treeLimits.depth) issue ??= { path: at, message: `nests deeper than ${treeLimits.depth} levels; flatten the layout` };
    else {
      nodes += copies;
      if (component.type === "repeat") {
        const { cells, rows } = maximumLayout(component);
        nodes += copies * rows;
        inner = copies * Math.max(1, cells);
        if (rows > 0) level += 1;
      }
      if (nodes > treeLimits.nodes) issue ??= { path, message: `has more than ${treeLimits.nodes} components` };
    }
    if (issue && limited) return issue;
    for (const [relative, child] of nested(component)) pending.push([child, `${at}.${relative}`, level, inner]);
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
      const declared = declaredKind(scope, value);
      const allowed = (spec.$comment ?? "").replace("stateKinds:", "").split(",").map((entry) => entry.trim());
      if (declared === undefined) issues.push({ path: field, message: `"${value}" is not declared in state` });
      else if (!allowed.includes(String(declared))) issues.push({ path: field, message: `state "${value}" is a ${declared}, not ${allowed.join(" or ")}` });
      continue;
    }
    if (typeof value !== "object" || value === null) continue;
    const reference = value as { input?: unknown; data?: unknown };
    if (typeof reference.input === "string") {
      const input = scope.inputs.get(reference.input);
      if (!input) {
        issues.push({ path: field, message: scope.allInputs.has(reference.input)
          ? `input "${reference.input}" can be hidden while this shows (it is in a switch case or a component with when); read it only inside that case or component`
          : `no field, stepper or toggle named "${reference.input}"` });
      }
      else if (!(kind === input || (kind === "text" && input === "number"))) {
        issues.push({ path: field, message: `input "${reference.input}" holds ${input}, not ${kind}` });
      }
    } else if (typeof reference.data === "string") {
      const key = reference.data;
      let held: "number" | "text" | undefined;
      if (key.startsWith("state.")) {
        held = stateKind(key, scope);
        if (!held) issues.push({ path: field, message: `"${key}" is not declared in state` });
      } else if (key.startsWith("query.")) {
        const found = queryType(key, scope.queries);
        if (found.issue) issues.push({ path: field, message: found.issue });
        held = found.kind === undefined ? undefined : found.kind === "number" ? "number" : "text";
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
  if (typeof component.when === "string") {
    const drawn = scope.siblingInputs?.get(component.when) ?? drawnInputs(component, new Map());
    scope = { ...scope, inputs: new Map([...drawn, ...scope.inputs]) };
  }
  const siblingInputs = new Map<string, Map<string, InputKind>>();
  if (component.type !== "switch") {
    for (const [, child] of nested(component)) {
      const when = (child as { when?: unknown } | null)?.when;
      if (typeof when === "string") siblingInputs.set(when, drawnInputs(child, siblingInputs.get(when) ?? new Map()));
    }
  }
  scope = { ...scope, siblingInputs };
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
  if (scope.inRepeat && interactiveTypes.has(component.type as string)) {
    issues.push({ path: `${path}.type`, message: `"${component.type}" cannot be inside a repeat` });
    return;
  }
  const segments = component.type === "segmentedBar" && Array.isArray(component.segments)
    ? component.segments.map((segment) => (typeof segment === "object" && segment !== null ? segment as Record<string, unknown> : {})) : [];
  const { root, validator } = byDefinition.get(definition)!;
  const result = validator.validate(node);
  if (!result.valid) {
    const declared = (schema.$defs[definition] as { properties?: Record<string, unknown> }).properties ?? {};
    const keyFields = new Set(["value", "goal", "when"].filter((field) => field in declared && typeof component[field] === "string").map((field) => `${path}.${field}`));
    if (component.type === "icon" && typeof component.name === "string" && /[{}]/.test(component.name)) keyFields.add(`${path}.name`);
    if (component.type === "repeat") keyFields.add(`${path}.count`);
    if (component.type === "repeat" && typeof component.columns === "number") keyFields.add(`${path}.columns`);
    segments.forEach((segment, index) => { if (typeof segment.value === "string") keyFields.add(`${path}.segments[${index}].value`); });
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
    if (key.startsWith("query.")) {
      const { kind, issue } = queryType(key, scope.queries);
      if (issue) issues.push({ path: `${path}.${field}`, message: issue });
      if (numeric && kind !== undefined && kind !== "number") issues.push({ path: `${path}.${field}`, message: `"${key}" is not a number` });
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
  const nameType = (key: string): { type: Type; issue?: string } => {
    if (key === "index") return scope.inRepeat ? { type: "number" } : { type: "any", issue: "index is only defined inside a repeat item" };
    if (key.startsWith("state.")) {
      const kind = stateKind(key, scope);
      return kind ? { type: kind } : { type: "any", issue: `"${key}" is not declared in state` };
    }
    if (key.startsWith("query.")) {
      const { type, issue } = queryType(key, scope.queries);
      return issue ? { type, issue } : { type };
    }
    if (!isDataKey(key)) return { type: "any", issue: unknownKey(key) };
    const type: Type = numericKeyValidator.validate(key).valid ? "number" : catalogBinding(key)?.kind === "date" ? "date" : "text";
    return key === dateNow || declared.has(key) ? { type } : { type, issue: `"${key}" is missing from dataBindings` };
  };
  const expression = (source: string, field: string, number = false, color = false, text?: string) => {
    let checked: ReturnType<typeof checkExpression>;
    let parsed: ReturnType<typeof parse>;
    try {
      parsed = parse(source);
      checked = checkExpression(parsed, nameType);
    } catch (error) {
      if (!(error instanceof ExpressionError)) throw error;
      issues.push({ path: `${path}.${field}`, message: `invalid expression: ${error.message}` });
      return;
    }
    for (const message of checked.issues) issues.push({ path: `${path}.${field}`, message });
    if (number) for (const message of unfit(checked.types, "number", "a number")) issues.push({ path: `${path}.${field}`, message });
    if (text) for (const message of unfit(checked.types, "text", text)) issues.push({ path: `${path}.${field}`, message });
    if (!color) return;
    for (const message of unfit(checked.types, "text", "a color name or #RRGGBB")) issues.push({ path: `${path}.${field}`, message });
    for (const text of resultTexts(parsed)) {
      if (!isColor(text)) issues.push({ path: `${path}.${field}`, message: `"${text}" is not a color; use a name such as red or #RRGGBB` });
    }
  };
  const computedColor = (value: unknown, field: string) => {
    if (typeof value === "string" && value.startsWith("=")) expression(value, field, false, true);
  };
  computedColor(component.color, "color");
  if (["vstack", "hstack", "zstack"].includes(String(component.type))) computedColor(component.background, "background");
  if (component.type === "shape") {
    computedColor(component.fill, "fill");
    computedColor(component.stroke, "stroke");
  }
  if (component.type === "segmentedBar") computedColor(component.track, "track");
  if (typeof component.when === "string" && component.when) expression(component.when, "when");
  if (typeof component.link === "string" && component.link.startsWith("=")) expression(component.link, "link", false, false, "a link");
  if (component.link !== undefined && interactive) {
    issues.push({ path: `${path}.link`, message: "only works in widgets; in layout use a button with system.openURL" });
  }
  if (component.completeReminder !== undefined) {
    const { completeReminder } = component;
    if (typeof completeReminder === "string" && completeReminder.startsWith("=")) expression(completeReminder, "completeReminder", false, false, "a reminder's id");
    if (interactive) {
      issues.push({ path: `${path}.completeReminder`, message: "only works in widgets; in layout use a button with reminders.setCompleted" });
    } else if (component.link !== undefined) {
      issues.push({ path: `${path}.completeReminder`, message: "cannot be on a component with link; a tap does one of them" });
    }
  }
  if (component.type === "repeat" && component.count !== undefined && !(typeof component.count === "string" && component.count.startsWith("=")) && !(Number.isInteger(component.count) && (component.count as number) >= 1 && (component.count as number) <= 60)) {
    issues.push({ path: `${path}.count`, message: "must be a whole number from 1 to 60, or an expression" });
  }
  if (component.type === "repeat" && typeof component.columns === "number" && !(Number.isInteger(component.columns) && component.columns >= 1 && component.columns <= 60)) {
    issues.push({ path: `${path}.columns`, message: "must be 1 to 60" });
  }
  for (const field of ["value", "goal", "count"]) {
    if (typeof component[field] !== "string") continue;
    const key = component[field] as string;
    if (key.startsWith("=")) expression(key, field, component.type !== "switch");
    else if (component.type === "repeat") continue;
    else if (component.type !== "switch") binding(key, field, true);
    else if (/[{}]/.test(key)) issues.push({ path: `${path}.value`, message: "a data key or state.<name> without braces, e.g. weather.condition" });
    else binding(key, field, false);
  }
  const checkTemplate = (text: string, field: string) => {
    const parts = parseTemplate(text);
    if (typeof parts === "string") {
      issues.push({ path: `${path}.${field}`, message: `invalid template: ${parts}` });
      return;
    }
    for (const part of parts) {
      if (typeof part === "string") continue;
      if ("key" in part) binding(part.key, field, false);
      else for (const message of checkExpression(part.expr, nameType).issues) issues.push({ path: `${path}.${field}`, message });
    }
  };
  const templateFields = component.type === "text" || component.type === "gauge" ? ["text"] : ["title", "subtitle"];
  for (const field of templateFields) {
    if (typeof component[field] === "string") checkTemplate(component[field], field);
  }
  segments.forEach(({ value, color, label }, index) => {
    const at = `segments[${index}]`;
    if (typeof value === "string") {
      if (value.startsWith("=")) expression(value, `${at}.value`, true);
      else binding(value, `${at}.value`, true);
    }
    computedColor(color, `${at}.color`);
    if (typeof label === "string") {
      if (/^[\p{White_Space}\u200B]+$/u.test(label)) issues.push({ path: `${path}.${at}.label`, message: "must not be empty" });
      checkTemplate(label, `${at}.label`);
    }
  });
  const key = component.type === "symbol" && typeof component.name === "string" ? /^\{([^{}:]+)\}$/.exec(component.name)?.[1] : undefined;
  if (key !== undefined) {
    if (symbolKeys.includes(key)) binding(key, "name", false);
    else if (!key.startsWith("state.") && !key.startsWith("query.") && !isDataKey(key)) issues.push({ path: `${path}.name`, message: unknownKey(key) });
    else issues.push({ path: `${path}.name`, message: `"${key}" does not hold an SF Symbol name; use a symbol key such as ${symbolKeys.slice(0, 3).join(", ")}` });
  }
  if (component.type === "icon") checkIcon(component, path, binding, issues);
  if ((component.type === "stepper" || component.type === "toggle") && typeof component.state === "string") {
    const wanted = component.type === "stepper" ? "number" : "flag";
    const kind = declaredKind(scope, component.state);
    if (kind === undefined) issues.push({ path: `${path}.state`, message: `"${component.state}" is not declared in state` });
    else if (kind !== wanted) issues.push({ path: `${path}.state`, message: `"${component.state}" is a ${kind} state, not ${wanted}` });
  }
  if (Array.isArray(component.actions)) {
    component.actions.forEach((invocation, index) => checkInvocation(invocation, `${path}.actions[${index}]`, scope, issues));
  }
  for (const [relative, child] of nested(component)) {
    let inner = component.type === "switch" ? { ...scope, inputs: drawnInputs(child, new Map(scope.inputs)) } : scope;
    if (relative === "item") inner = { ...inner, inRepeat: true };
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
    else if (!key.startsWith("state.") && !key.startsWith("query.") && !isDataKey(key)) issues.push({ path: `${path}.name`, message: unknownKey(key) });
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
    copy.widgets = Object.fromEntries(Object.entries(widgets).map(([family, tree]) => [family, widgetOptions.has(family) ? tree : standIn(tree)]));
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

  const { name, dataBindings, state, queries, layout, widgets } = manifest as Record<string, unknown>;
  if (typeof name === "string" && name.length > 0 && /^[\p{Zs}\t]*$/u.test(name)) {
    issues.push({ path: "name", message: "must not be only whitespace" });
  }
  const scope: Scope = {
    declared: new Set(Array.isArray(dataBindings) ? dataBindings.filter((key) => typeof key === "string") : []),
    state: typeof state === "object" && state !== null && !Array.isArray(state) ? (state as Scope["state"]) : {},
    queries: typeof queries === "object" && queries !== null && !Array.isArray(queries) ? (queries as Record<string, unknown>) : {},
    inputs: new Map(),
    allInputs: new Map(),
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
  for (const [queryName, query] of Object.entries(scope.queries).sort(([a], [b]) => (a < b ? -1 : 1))) issues.push(...queryIssues(queryName, query));
  checkWeb((manifest as Record<string, unknown>).web, issues);
  const fits = (node: unknown, path: string) => {
    const issue = oversized(node, path);
    if (issue) issues.push(issue);
    return !issue;
  };
  if (layout !== undefined && fits(layout, "layout")) {
    collectInputs(layout, "layout", scope.allInputs, issues);
    drawnInputs(layout, scope.inputs);
    checkNode(layout, "layout", scope, issues);
  }
  if (typeof widgets === "object" && widgets !== null) {
    const { tapToggle } = widgets as Record<string, unknown>;
    if (typeof tapToggle === "string") {
      const kind = declaredKind(scope, tapToggle);
      if (kind === undefined) issues.push({ path: "widgets.tapToggle", message: `"${tapToggle}" is not declared in state` });
      else if (kind !== "flag") issues.push({ path: "widgets.tapToggle", message: `"${tapToggle}" is a ${kind} state, not flag` });
    }
    const families = Object.entries(widgets).filter(([family]) => !widgetOptions.has(family));
    for (const [family, node] of families) if (fits(node, `widgets.${family}`)) checkNode(node, `widgets.${family}`, scope, issues, false);
    if (web && record.web === undefined && record.layout === undefined && families.length === 0 && Object.keys(widgets).some((key) => widgetOptions.has(key))) {
      issues.push({ path: "widgets", message: "a widget-only manifest needs at least one widget family" });
    }
  }
  const checked = withinTreeLimits(record);
  if (issues.length === 0 && !(web ? sharedFullQuick : fullQuick).validate(checked).valid) {
    const strict = (web ? sharedFull : full).validate(checked);
    if (!strict.valid) issues.push(...schemaIssues(web ? sharedFullSchema : fullSchema, strict.errors, ""));
  }
  return issues;
}
