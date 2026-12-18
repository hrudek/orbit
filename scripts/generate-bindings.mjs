import { readFileSync, writeFileSync } from "node:fs";
import { fileURLToPath } from "node:url";

const path = (relative) => fileURLToPath(new URL(`../${relative}`, import.meta.url));
const source = JSON.parse(readFileSync(path("docs/data-bindings.json"), "utf8"));
const healthSources = source.sources.filter((entry) => !entry.system).map((entry) => entry.source).filter((name) => !["clock", "steps"].includes(name));
const kinds = ["number", "date", "text"];
const displays = Object.keys(source.displays);

const quantityTypes = source.quantities.flatMap((group) => group.types.map((type) => ({ ...type, group: group.group })));
const categoryTypes = source.categories.flatMap((group) =>
  group.types.map((type) => ({ values: group.values, ...type, group: group.group })));
const allTypes = [...quantityTypes, ...categoryTypes];

function fixedSegments() {
  return source.sources.flatMap((entry) => entry.keys.map((binding) => binding.key.split(".")[1]).filter(Boolean));
}

function fail(message) {
  console.error(`docs/data-bindings.json: ${message}`);
  process.exit(1);
}

const seenKeys = new Set();
for (const { keys } of source.sources) {
  for (const binding of keys) {
    if (seenKeys.has(binding.key)) fail(`duplicate key ${binding.key}`);
    seenKeys.add(binding.key);
    if (!kinds.includes(binding.kind)) fail(`${binding.key}: unknown kind ${binding.kind}`);
    if (binding.display && !displays.includes(binding.display)) fail(`${binding.key}: unknown display ${binding.display}`);
    if (binding.kind === "number" && !binding.display) fail(`${binding.key}: a number needs a display`);
    if ((binding.display === "symbol") !== Boolean(binding.symbol)) fail(`${binding.key}: a symbol goes with display "symbol" only`);
    if (binding.icon && (binding.kind !== "text" || binding.sfSymbol)) fail(`${binding.key}: an icon needs a non-SF Symbol text key`);
    if (binding.sfSymbol && binding.kind !== "text") fail(`${binding.key}: only text keys hold SF Symbol names`);
  }
}
const seenTypes = new Set(fixedSegments());
for (const type of allTypes) {
  if (seenTypes.has(type.id)) fail(`duplicate type id ${type.id}`);
  seenTypes.add(type.id);
  if (!/^[a-z][A-Za-z0-9]*$/.test(type.id)) fail(`type id ${type.id} must be lowerCamelCase`);
}
for (const type of categoryTypes) {
  if (type.values && !source.healthKitNames[type.values]) fail(`${type.id}: no value texts ${type.values} in healthKitNames`);
}
for (const type of quantityTypes) {
  if (!["cumulative", "discrete"].includes(type.aggregation)) fail(`${type.id}: unknown aggregation ${type.aggregation}`);
  if (!displays.includes(type.display)) fail(`${type.id}: unknown display ${type.display}`);
  if ((type.display === "symbol") !== Boolean(type.symbol)) fail(`${type.id}: a symbol goes with display "symbol" only`);
}

const upperFirst = (text) => text[0].toUpperCase() + text.slice(1);
const identifier = (type, prefix) => type.rawValue ?? type.identifier ?? `${prefix}${upperFirst(type.id)}`;
const aggregationClass = (type) => type.aggregation ?? "category";
const suffixes = (name) => source.aggregations[name];
const allSuffixes = [...new Set(Object.values(source.aggregations).flatMap((list) => list.map((entry) => entry.suffix)))];
const sourceOf = (name) => source.sources.find((entry) => entry.source === name);

const actionSource = JSON.parse(readFileSync(path("docs/actions.json"), "utf8"));
const failAction = (message) => {
  console.error(`docs/actions.json: ${message}`);
  process.exit(1);
};
const paramTypes = ["number", "text", "bool", "choice", "state"];
const stateKinds = ["number", "text", "flag", "list"];
const categoryIDs = actionSource.categories.map((category) => category.id);
const actionNameTables = new Set();
const symptomIDs = source.categories.filter((group) => group.values === "HKCategoryValueSeverity")
  .flatMap((group) => group.types.filter((type) => !type.values).map((type) => type.id));
if (symptomIDs.length === 0) failAction("no symptom types in docs/data-bindings.json");
function choiceValues(action, param) {
  if (Array.isArray(param.values)) return param.values;
  if (param.values === "$symptoms") return symptomIDs;
  const table = typeof param.values === "string" && param.values.startsWith("$names:") ? param.values.slice(7) : undefined;
  if (!table || !source.healthKitNames[table]) failAction(`${action.id}.${param.name}: unknown values ${param.values}`);
  actionNameTables.add(table);
  return Object.keys(source.healthKitNames[table]);
}
const seenActions = new Set();
const actions = actionSource.actions.map((action) => {
  if (seenActions.has(action.id)) failAction(`duplicate action ${action.id}`);
  seenActions.add(action.id);
  if (!/^[a-z]+\.[a-z][A-Za-z0-9]*$/.test(action.id)) failAction(`${action.id}: ids are <area>.<lowerCamelCase>`);
  if (!categoryIDs.includes(action.category)) failAction(`${action.id}: unknown category ${action.category}`);
  if (!action.title || !action.grant) failAction(`${action.id}: needs a title and a grant text`);
  const names = new Set();
  const params = action.params.map((param) => {
    if (names.has(param.name)) failAction(`${action.id}: duplicate parameter ${param.name}`);
    names.add(param.name);
    if (!paramTypes.includes(param.type)) failAction(`${action.id}.${param.name}: unknown type ${param.type}`);
    if (param.type === "number" && (param.min === undefined || param.max === undefined || param.min > param.max)) {
      failAction(`${action.id}.${param.name}: a number needs min <= max`);
    }
    if (param.type === "text" && !param.maxLength) failAction(`${action.id}.${param.name}: text needs a maxLength`);
    if (param.type === "state" && !(param.stateKinds ?? []).every((kind) => stateKinds.includes(kind))) {
      failAction(`${action.id}.${param.name}: unknown state kind`);
    }
    const values = param.type === "choice" ? choiceValues(action, param) : undefined;
    if (param.default !== undefined && param.required) failAction(`${action.id}.${param.name}: a required parameter has no default`);
    if (values && param.default !== undefined && !values.includes(param.default)) failAction(`${action.id}.${param.name}: default not in values`);
    return { ...param, values };
  });
  if (action.health) {
    const type = quantityTypes.find((entry) => entry.id === action.health.type);
    if (!type) failAction(`${action.id}: unknown quantity type ${action.health.type}`);
    if (!names.has(action.health.param)) failAction(`${action.id}: no parameter ${action.health.param}`);
    return { ...action, params, health: { ...action.health, identifier: identifier(type, "HKQuantityTypeIdentifier") } };
  }
  return { ...action, params };
});
const urlSchemes = actionSource.urlSchemes;
if (!urlSchemes?.length || !urlSchemes.every((scheme) => /^[a-z][a-z0-9+.-]*$/.test(scheme))) failAction("urlSchemes must be lowercase schemes");
if (urlSchemes.includes("shortcuts")) failAction("shortcuts: links go through system.runShortcut only");
const urlPattern = `^(${urlSchemes.join("|")}):`;
for (const entry of actionSource.unsupported) {
  if (seenActions.has(entry.id)) failAction(`${entry.id} is both supported and unsupported`);
}

const swiftString = (text) => JSON.stringify(text);
const swiftOptional = (value, render = swiftString) => (value === undefined ? "nil" : render(value));
const swiftInts = (values) => `[${values.join(", ")}]`;

function swiftSource(entry, binding) {
  if (entry.source === "clock") return ".clock";
  if (entry.source === "steps") return ".steps";
  if (entry.system) return `.system(.${entry.source})`;
  return `.health(.${entry.source}(.${binding.field}))`;
}

function swiftFieldEnum(name) {
  const fields = sourceOf(name).keys.map((binding) => binding.field);
  return `public enum ${upperFirst(name)}Field: String, CaseIterable, Sendable {\n    case ${fields.join(", ")}\n}\n`;
}

function swiftAggregations(name) {
  return suffixes(name)
    .map((entry) => `        AggregationSpec(.${entry.suffix}, kind: .${entry.kind}, display: ${entry.display ? `.${entry.display}` : "nil"}),`)
    .join("\n");
}

function swiftType(type) {
  const sample = type.aggregation
    ? `.quantity(cumulative: ${type.aggregation === "cumulative"}, unit: ${swiftString(type.unit)})`
    : `.category(countValues: ${swiftOptional(type.countValues, swiftInts)}, ignoreValues: ${swiftInts(type.ignoreValues ?? [])}, ` +
      `hasValueTexts: ${Boolean(type.values)})`;
  const prefix = type.aggregation ? "HKQuantityTypeIdentifier" : "HKCategoryTypeIdentifier";
  return `        HealthType(id: ${swiftString(type.id)}, identifier: ${swiftString(identifier(type, prefix))}, title: ${swiftString(type.title)}, germanAlias: ${swiftOptional(type.germanAlias)},\n` +
    `                   sample: ${sample}, display: .${type.display ?? "count"}, symbol: ${swiftOptional(type.symbol)}),`;
}

function swiftDictionary(entries, indent = "        ") {
  return entries.length ? `[\n${entries.map((entry) => `${indent}${entry},`).join("\n")}\n${indent.slice(4)}]` : "[:]";
}

const swift = `// Generated from docs/data-bindings.json by scripts/generate-bindings.mjs. Do not edit.

${healthSources.map(swiftFieldEnum).join("\n")}
public enum HealthAggregation: String, CaseIterable, Sendable {
    case ${allSuffixes.join(", ")}
}

extension DataCatalog {
    static let sourceKeys: [DataBinding] = [
${source.sources.flatMap((entry) => entry.keys.map((binding) =>
  `        DataBinding(key: ${swiftString(binding.key)}, kind: .${binding.kind}, display: ${binding.display ? `.${binding.display}` : "nil"}, ` +
  `${binding.symbol ? `symbol: ${swiftString(binding.symbol)}, ` : ""}${binding.sfSymbol ? "isSymbolName: true, " : ""}${binding.icon ? "isIconName: true, " : ""}source: ${swiftSource(entry, binding)}),`)).join("\n")}
    ]

    static let sourceTitles: [String: SourceTitle] = ${swiftDictionary(source.sources.map((entry) =>
  `${swiftString(entry.source)}: SourceTitle(title: ${swiftString(entry.title)}, germanAlias: ${swiftOptional(entry.germanAlias)}, noData: ${swiftOptional(entry.noData)})`))}

    static let cumulativeAggregations: [AggregationSpec] = [
${swiftAggregations("cumulative")}
    ]

    static let discreteAggregations: [AggregationSpec] = [
${swiftAggregations("discrete")}
    ]

    static let categoryAggregations: [AggregationSpec] = [
${swiftAggregations("category")}
    ]

    static let categoryValueAggregations: [AggregationSpec] = [
${swiftAggregations("categoryValue")}
    ]

    /// Sources iOS shares only through its per-object sheet.
    static let perObjectSources: Set<String> = [${source.sources.filter((entry) => entry.perObject).map((entry) => swiftString(entry.source)).join(", ")}]

    static let healthTypes: [HealthType] = [
${allTypes.map(swiftType).join("\n")}
    ]

    static let characteristicValues: [CharacteristicField: [Int: String]] = ${swiftDictionary(
  Object.entries(source.characteristicValues).map(([field, values]) =>
    `.${field}: [${Object.entries(values).map(([raw, text]) => `${raw}: ${swiftString(text)}`).join(", ")}]`))}

    static let workoutActivityNames: [UInt: String] = ${swiftDictionary(
  Object.entries(source.workoutActivities).map(([raw, text]) => `${raw}: ${swiftString(text)}`))}
}
`;

const names = Object.entries(source.healthKitNames).filter(([name]) => !name.startsWith("$"));
const lowerFirst = (text) => text.replace(/^[A-Z0-9]+(?=[A-Z][a-z])|^[A-Z]/, (head) => head.toLowerCase());
const namesProperty = (type) => lowerFirst(type.replace(/^HK/, "").replace(/\./g, ""));
const healthKitNames = `// Generated from docs/data-bindings.json by scripts/generate-bindings.mjs. Do not edit.
import HealthKit

/// Display texts for HealthKit values, keyed by HealthKit's own enums so the compiler checks every name.
enum HealthKitNames {
${names.map(([type, values]) => `    static let ${namesProperty(type)}: [${type}: String] = ${swiftDictionary(
  Object.entries(values).map(([name, text]) => `${type}.${name}: ${swiftString(text)}`), "        ")}`).join("\n\n")}

${names.filter(([type]) => actionNameTables.has(type)).map(([type, values]) =>
  `    /// The values mini-app actions name, by their case name.\n    static let ${namesProperty(type)}ByName: [String: ${type}] = ${swiftDictionary(
  Object.keys(values).map((name) => `${swiftString(name)}: ${type}.${name}`), "        ")}`).join("\n\n")}

    /// The display text of a category sample's value, for \`health.<type>.latestValue\`.
    static func categoryValueText(typeID: String, value: Int) -> String? {
        switch typeID {
${Object.entries(Object.groupBy(categoryTypes.filter((type) => type.values), (type) => type.values)).map(([table, types]) =>
  `        case ${types.map((type) => swiftString(type.id)).join(", ")}:\n` +
  `            ${table}(rawValue: value).flatMap { ${namesProperty(table)}[$0] }`).join("\n")}
        default: nil
        }
    }
}
`;

const fixedKeys = source.sources.flatMap((entry) => entry.keys);
const regex = (list) => list.join("|");
function patterns(numericOnly) {
  return ["cumulative", "discrete", "category"].map((name) => {
    const ids = allTypes.filter((type) => aggregationClass(type) === name).map((type) => type.id);
    const allowed = suffixes(name).filter((entry) => !numericOnly || entry.kind === "number").map((entry) => entry.suffix);
    return { type: "string", pattern: `^health\\.(${regex(ids)})\\.(${regex(allowed)})$` };
  });
}
function valuePattern() {
  const ids = categoryTypes.filter((type) => type.values).map((type) => type.id);
  return { type: "string", pattern: `^health\\.(${regex(ids)})\\.(${regex(suffixes("categoryValue").map((entry) => entry.suffix))})$` };
}
const keyDefinitions = {
  dataKey: {
    description: "A data key; see the Data keys section of docs/miniapp-format.md.",
    anyOf: [{ enum: fixedKeys.map((binding) => binding.key) }, ...patterns(false), valuePattern()],
  },
  numericKey: {
    description: "A data key that holds a number.",
    anyOf: [{ enum: fixedKeys.filter((binding) => binding.kind === "number").map((binding) => binding.key) }, ...patterns(true)],
  },
  iconKey: {
    description: "A data key whose text is an Orbit icon name.",
    enum: fixedKeys.filter((binding) => binding.icon).map((binding) => binding.key),
  },
  iconTemplate: {
    description: "A dynamic icon name: {key} of an iconKey.",
    enum: fixedKeys.filter((binding) => binding.icon).map((binding) => `{${binding.key}}`),
  },
  symbolKey: {
    description: "A data key whose text is an SF Symbol name, for a symbol component's name {key}.",
    enum: fixedKeys.filter((binding) => binding.sfSymbol).map((binding) => binding.key),
  },
};

const schemaPath = path("docs/miniapp.schema.json");
const schemaText = readFileSync(schemaPath, "utf8");
const definitionsStart = schemaText.indexOf('    "dataKey": {');
const definitionsEnd = schemaText.indexOf('    "operand": {');
if (definitionsStart < 0 || definitionsEnd < definitionsStart) fail("docs/miniapp.schema.json: dataKey and operand definitions not found");
const renderedDefinitions = Object.entries(keyDefinitions)
  .map(([name, definition]) => `    ${JSON.stringify(name)}: ${JSON.stringify(definition, null, 2).replace(/\n/g, "\n    ")},\n`)
  .join("");
const schema = schemaText.slice(0, definitionsStart) + renderedDefinitions + schemaText.slice(definitionsEnd);
JSON.parse(schema);

const code = (text) => `\`${text}\``;
const cell = (text) => text.replace(/\|/g, "\\|");
// With `compact`, slots `base2.field` … `baseN.field` that repeat `base1.field` exactly share its row.
const slotKey = (key) => key.match(/^(.*\D)(\d+)\.([^.]+)$/);
const slotName = (slot, n) => `${slot[1]}${n}.${slot[3]}`;
const sameBinding = (a, b) => a && b && a.kind === b.kind && a.display === b.display && a.summary === b.summary;
function keyTable(keys, compact) {
  const byKey = new Map(keys.map((binding) => [binding.key, binding]));
  const rows = keys.flatMap((binding) => {
    const slot = compact && slotKey(binding.key);
    const repeats = (n) => slot && sameBinding(binding, byKey.get(slotName(slot, n)));
    if (slot && slot[2] !== "1" && repeats(1)) return [];
    let last = 1;
    while (slot?.[2] === "1" && repeats(last + 1)) last += 1;
    const name = last > 1 ? `${code(binding.key)} … ${code(slotName(slot, last))}` : code(binding.key);
    return [`| ${name} | ${binding.kind}${binding.sfSymbol ? " (SF Symbol)" : binding.icon ? " (icon)" : ""} | ${binding.display ?? "–"} | ${cell(binding.summary)} |`];
  });
  return ["| Key | Kind | Display | |", "|---|---|---|---|", ...rows].join("\n");
}
function aggregationTable(name) {
  return ["| Aggregation | Kind | |", "|---|---|---|",
    ...suffixes(name).map((entry) => `| ${code(entry.suffix)} | ${entry.kind}${entry.display ? ` (${entry.display})` : ""} | ${entry.summary} |`)].join("\n");
}
function valueTexts(type, group) {
  const table = type.values ?? group.values;
  return table ? Object.values(source.healthKitNames[table]).map(code).join(", ") : "–";
}
const withAlias = (entry) => entry.germanAlias && entry.germanAlias !== entry.title ? `${entry.title} (German: ${entry.germanAlias})` : entry.title;
function typeTable(groups, quantity) {
  return groups.map((group) => [
    `**${group.group}**${group.summary ? ` – ${group.summary}` : ""}`,
    "",
    quantity ? "| Type | | Aggregation | Display |\n|---|---|---|---|" : "| Type | | Value texts |\n|---|---|---|",
    ...group.types.map((type) => quantity
      ? `| ${code(type.id)} | ${withAlias(type)} | ${type.aggregation} | ${type.display}${type.symbol ? ` (${cell(type.symbol)})` : ""} |`
      : `| ${code(type.id)} | ${withAlias(type)} | ${valueTexts(type, group)} |`),
  ].join("\n")).join("\n\n");
}

const keysMarkdown = (compact) => `<!-- Generated from docs/data-bindings.json by scripts/generate-bindings.mjs. Do not edit. -->
Values are stored in a fixed unit; \`{key:unit}\` shows a number in its key's display in the
device's region, \`{key:duration}\` shows seconds as hours and minutes.

| Display | |
|---|---|
${Object.entries(source.displays).map(([name, text]) => `| ${code(name)} | ${text} |`).join("\n")}

${source.sources.map((entry) => `### ${withAlias(entry)}

${entry.summary ? `${entry.summary}\n\n` : ""}${keyTable(entry.keys, compact)}`).join("\n\n")}

### Health data by type

Every readable HealthKit quantity and category type is a key \`health.<type>.<aggregation>\`, for
example \`health.restingHeartRate.latest\` or \`health.dietaryWater.today\`. Which aggregations a
type has depends on how HealthKit adds up its samples. Days, weeks and midnight follow the
device's calendar and time zone.

Quantities that add up (\`cumulative\`, such as steps or energy):

${aggregationTable("cumulative")}

Quantities that are measured (\`discrete\`, such as heart rate or weight):

${aggregationTable("discrete")}

Category types (entries such as mindful sessions, symptoms or notifications):

${aggregationTable("category")}

Category types with value texts (listed below) also have:

${aggregationTable("categoryValue")}

${typeTable(source.quantities, true)}

Category types:

${typeTable(source.categories, false)}

Not available:

${[...source.unsupported.map((entry) => entry.reason), source.unsupportedWithoutIdentifier,
  "Sleep analysis is not a generic category type: the `health.sleep.*` keys above cover it."].map((text) => `- ${text}`).join("\n")}`;

function withKeySection(relative, compact = false) {
  const text = readFileSync(path(relative), "utf8");
  const begin = "<!-- data-keys:begin -->\n";
  const end = "\n<!-- data-keys:end -->";
  const start = text.indexOf(begin);
  const stop = text.indexOf(end);
  if (start < 0 || stop < start) fail(`${relative}: data-keys markers not found`);
  return text.slice(0, start + begin.length) + keysMarkdown(compact) + text.slice(stop);
}
const skillKeysPath = "integrations/executor-orbit/skills/orbit-app/references/data-keys.md";
const skillActionsPath = "integrations/executor-orbit/skills/orbit-app/references/actions.md";

const swiftValue = (value) => typeof value === "boolean" ? `.bool(${value})` : typeof value === "number" ? `.number(${value})` : `.text(${swiftString(value)})`;
function swiftParam(param) {
  const parts = [`name: ${swiftString(param.name)}`, `type: .${param.type}`];
  if (param.required) parts.push("required: true");
  if (param.min !== undefined) parts.push(`min: ${param.min}`, `max: ${param.max}`);
  if (param.maxLength) parts.push(`maxLength: ${param.maxLength}`);
  if (param.values) parts.push(`values: [${param.values.map(swiftString).join(", ")}]`);
  if (param.stateKinds) parts.push(`stateKinds: [${param.stateKinds.map((kind) => `.${kind}`).join(", ")}]`);
  if (param.default !== undefined) parts.push(`defaultValue: ${swiftValue(param.default)}`);
  if (param.format === "url") parts.push("isURL: true");
  return `ActionParamSpec(${parts.join(", ")})`;
}
function swiftAction(action) {
  const health = action.health
    ? `,\n                   health: HealthQuantityWrite(typeID: ${swiftString(action.health.type)}, identifier: ${swiftString(action.health.identifier)}, ` +
      `param: ${swiftString(action.health.param)}, unit: ${swiftString(action.health.unit)}, scale: ${action.health.scale ?? 1})`
    : "";
  const params = action.params.length
    ? `[\n${action.params.map((param) => `                       ${swiftParam(param)},`).join("\n")}\n                   ]`
    : "[]";
  return `        ActionSpec(id: ${swiftString(action.id)}, category: .${action.category}, title: ${swiftString(action.title)}, ` +
    `grantText: ${swiftString(action.grant)}, destructive: ${Boolean(action.destructive)},\n                   params: ${params}${health}),`;
}
const limits = actionSource.limits;
const actionsSwift = `// Generated from docs/actions.json by scripts/generate-bindings.mjs. Do not edit.

public enum ActionCategory: String, CaseIterable, Codable, Sendable {
    case ${categoryIDs.join(", ")}
}

extension ActionCatalog {
    public static let actionsPerComponent = ${limits.actionsPerComponent}
    public static let perMiniAppPerMinute = ${limits.perMiniAppPerMinute}
    public static let perActionPerMinute = ${limits.perActionPerMinute}
    public static let textLength = ${limits.textLength}
    public static let listLength = ${limits.listLength}
    /// Schemes \`system.openURL\` opens; the schema requires a literal link to match \`${urlPattern}\`.
    public static let urlSchemes: Set<String> = [${urlSchemes.map(swiftString).join(", ")}]

    public static let categories: [ActionCategoryInfo] = [
${actionSource.categories.map((category) => `        ActionCategoryInfo(category: .${category.id}, title: ${swiftString(category.title)}, symbol: ${swiftString(category.symbol)}, ` +
  `needsGrant: ${category.grant}, permission: ${swiftString(category.permission)}),`).join("\n")}
    ]

    public static let actions: [ActionSpec] = [
${actions.map(swiftAction).join("\n")}
    ]

    public static let unsupported: [UnsupportedAction] = [
${actionSource.unsupported.map((entry) => `        UnsupportedAction(id: ${swiftString(entry.id)}, title: ${swiftString(entry.title)}, reason: ${swiftString(entry.reason)}),`).join("\n")}
    ]
}
`;

const ref = (name) => ({ $ref: `#/$defs/${name}` });
function paramSchema(param) {
  switch (param.type) {
    case "number": return { anyOf: [{ type: "number", minimum: param.min, maximum: param.max }, ref("paramRef")] };
    case "text": return { anyOf: [{ type: "string", minLength: param.required ? 1 : 0, maxLength: param.maxLength,
      ...(param.format === "url" ? { pattern: urlPattern } : {}) }, ref("paramRef")] };
    case "bool": return { anyOf: [{ type: "boolean" }, ref("inputRef")] };
    case "choice": return { enum: param.values };
    case "state": return { ...ref("stateName"), $comment: `stateKinds: ${param.stateKinds.join(", ")}` };
  }
}
const invocationBranches = actions.map((action) => {
  const required = action.params.filter((param) => param.required).map((param) => param.name);
  const params = {
    type: "object",
    additionalProperties: false,
    ...(required.length ? { required } : {}),
    properties: Object.fromEntries(action.params.map((param) => [param.name, paramSchema(param)])),
  };
  return {
    if: { required: ["action"], properties: { action: { const: action.id } } },
    then: { ...(required.length ? { required: ["params"] } : {}), properties: { params } },
  };
});
const invocationHead = {
  description: "One action a component runs; see the Actions section of docs/miniapp-format.md.",
  type: "object",
  additionalProperties: false,
  required: ["action"],
  properties: { action: { enum: actions.map((action) => action.id) }, params: { type: "object" } },
};
const renderedInvocation = JSON.stringify(invocationHead, null, 2).replace(/\n}$/, ",\n").replace(/\n/g, "\n    ") +
  `  "allOf": [\n${invocationBranches.map((branch) => `        ${JSON.stringify(branch)}`).join(",\n")}\n      ]\n    }`;
const invocationStart = schema.indexOf('    "invocation": {');
const invocationEnd = schema.indexOf('    "inputRef": {');
if (invocationStart < 0 || invocationEnd < invocationStart) fail("docs/miniapp.schema.json: invocation and inputRef definitions not found");
/** JSON on one line, spaced like the hand-written schema. */
const inline = (value) => Array.isArray(value) ? `[${value.map(inline).join(", ")}]`
  : value && typeof value === "object" ? `{ ${Object.entries(value).map(([key, item]) => `${JSON.stringify(key)}: ${inline(item)}`).join(", ")} }`
  : JSON.stringify(value);
const linkDefinition = {
  description: `Revision 2.6: in a Home Screen widget, a tap on the component opens this link (${urlSchemes.map((scheme) => `${scheme}:`).join(", ")}), or the link an expression computes, such as "=calendarURL(calendar.next.start)". See Links in docs/miniapp-format.md.`,
  anyOf: [{ type: "string", pattern: urlPattern, maxLength: 2000 }, ref("expression")],
};
if (!/^    "link": \{.*\},$/m.test(schema)) fail("docs/miniapp.schema.json: link definition not found");
const fullSchema = (schema.slice(0, invocationStart) +
  `    "invocation": ${renderedInvocation},\n` + schema.slice(invocationEnd))
  .replace(/^    "link": \{.*\},$/m, `    "link": ${inline(linkDefinition)},`);
JSON.parse(fullSchema);

function paramText(param) {
  const parts = [];
  if (param.type === "number") parts.push(`number ${param.min}…${param.max}`);
  else if (param.type === "text") parts.push(`text ≤ ${param.maxLength}${param.format === "url" ? ", a link" : ""}`);
  else if (param.type === "choice") parts.push(param.values.length > 12 ? `one of ${param.values.slice(0, 8).map(code).join(", ")}, … (${param.values.length})` : `one of ${param.values.map(code).join(", ")}`);
  else if (param.type === "state") parts.push(`state name (${param.stateKinds.join(", ")})`);
  else parts.push(param.type);
  if (param.default !== undefined) parts.push(`default ${code(JSON.stringify(param.default))}`);
  return `${param.required ? `**${code(param.name)}**` : code(param.name)}: ${parts.join(", ")}${param.summary ? `. ${param.summary}` : ""}`;
}
const longChoices = actions.flatMap((action) => action.params.filter((param) => param.values && param.values.length > 12)
  .map((param) => `- ${code(action.id)} ${code(param.name)}: ${param.values.map(code).join(", ")}`));
const actionsMarkdown = `<!-- Generated from docs/actions.json by scripts/generate-bindings.mjs. Do not edit. -->
Parameters in bold are required. A component runs at most ${limits.actionsPerComponent} actions; Orbit runs at most
${limits.perMiniAppPerMinute} actions a minute per app and ${limits.perActionPerMinute} of the same action. Destructive actions always ask
for confirmation.

${actionSource.categories.map((category) => {
  const list = actions.filter((action) => action.category === category.id);
  return `### ${category.title}

${category.grant ? "Needs the owner's grant for this app. " : "Needs no grant. "}${category.permission}

| Action | Parameters | |
|---|---|---|
${list.map((action) => `| ${code(action.id)}${action.destructive ? " (destructive)" : ""} | ${action.params.length ? cell(action.params.map(paramText).join("<br>")) : "–"} | ${cell(action.summary ?? action.title)} |`).join("\n")}`;
}).join("\n\n")}

Long value lists:

${longChoices.join("\n")}

### Not possible

${actionSource.unsupported.map((entry) => `- ${code(entry.id)} – ${entry.title}: ${entry.reason}`).join("\n")}`;

function withActionSection(text, relative) {
  const begin = "<!-- actions:begin -->\n";
  const end = "\n<!-- actions:end -->";
  const start = text.indexOf(begin);
  const stop = text.indexOf(end);
  if (start < 0 || stop < start) fail(`${relative}: actions markers not found`);
  return text.slice(0, start + begin.length) + actionsMarkdown + text.slice(stop);
}

const outputs = [
  ["Shared/MiniApp/DataBindings.generated.swift", swift],
  ["Orbit/Health/HealthKitNames.generated.swift", healthKitNames],
  ["Shared/MiniApp/Actions.generated.swift", actionsSwift],
  ["docs/miniapp.schema.json", fullSchema],
  ["docs/miniapp-format.md", withActionSection(withKeySection("docs/miniapp-format.md"), "docs/miniapp-format.md")],
  [skillKeysPath, withKeySection(skillKeysPath, true)],
  [skillActionsPath, withActionSection(readFileSync(path(skillActionsPath), "utf8"), skillActionsPath)],
];
const check = process.argv.includes("--check");
let stale = false;
for (const [relative, content] of outputs) {
  let current = "";
  try {
    current = readFileSync(path(relative), "utf8");
  } catch {}
  if (current === content) continue;
  if (check) {
    console.error(`${relative} is out of date: run node scripts/generate-bindings.mjs`);
    stale = true;
  } else {
    writeFileSync(path(relative), content);
  }
}
if (stale) process.exit(1);
