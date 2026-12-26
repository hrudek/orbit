import { widgetOptions } from "../validate.js";

type Node = Record<string, unknown> & { type?: string };

const stacks = new Set(["vstack", "hstack", "zstack"]);
const fonts = new Set(["text", "number", "symbol"]);
const heavy = new Set(["bold", "heavy", "black"]);
const rootAlignment: Record<string, string> = { vstack: "leading", hstack: "top", zstack: "topLeading" };
const pinned = (frame: unknown) => {
  const f = frame as Record<string, unknown> | undefined;
  return f?.maxWidth === "infinity" && f?.maxHeight === "infinity" && f?.alignment === "topLeading";
};

function childrenOf(node: Node): Node[] {
  const switchCases = node.type === "switch"
    ? [...Object.values((node.cases ?? {}) as Record<string, Node>), node.default, node.missing]
    : [];
  return [...((node.children ?? []) as Node[]), node.item as Node, ...switchCases].filter((n): n is Node => !!n && typeof n === "object");
}

export function lintWidget(family: string, root: Node, { pinRoot = true, ownBackground = false } = {}): string[] {
  const problems: string[] = [];
  const accessory = family.startsWith("accessory");
  if (pinRoot && (family.startsWith("system") || family === "accessoryRectangular")) {
    if (!pinned(root.frame)) problems.push(`${family}: the root needs frame { maxWidth: infinity, maxHeight: infinity, alignment: topLeading }`);
    const want = rootAlignment[root.type ?? ""];
    if (want && root.alignment !== want) problems.push(`${family}: a ${root.type} root needs alignment ${want}`);
  }
  if (root.expand !== undefined) problems.push(`${family}: expand on the root`);

  const visit = (node: Node, path: string, onFill: boolean, color: unknown) => {
    color = node.color ?? color;
    onFill ||= stacks.has(node.type ?? "") && node.background !== undefined;
    if (onFill && (node.type === "text" || node.type === "number") && (color === undefined || color === "primary" || color === "secondary")) {
      problems.push(`${path}: text on the widget's own background without a palette color`);
    }
    if (fonts.has(node.type ?? "") && "style" in node) problems.push(`${path}: style in a widget, set size`);
    if (fonts.has(node.type ?? "") && heavy.has(node.weight as string)) problems.push(`${path}: weight ${node.weight}, the type scale stops at semibold`);
    if (node.type === "icon" && /^(weather\.|\{weather\.)/.test(String(node.name)) && node.matchSymbol !== true) {
      problems.push(`${path}: weather glyph without matchSymbol: true`);
    }
    if (node.expand === true) problems.push(`${path}: expand: true centers, pin with frame instead`);
    if (accessory && node.expand !== undefined) problems.push(`${path}: expand in a Lock Screen widget`);
    if (accessory && stacks.has(node.type ?? "") && node.background !== undefined) problems.push(`${path}: stack background on the Lock Screen`);
    if ((node.type === "text" || node.type === "number") && family !== "accessoryInline") {
      const size = node.size as number | undefined;
      if (size === undefined) problems.push(`${path}: text without size`);
      else {
        const minScale = (node.minScale as number | undefined) ?? (node.type === "number" ? 0.5 : 1);
        if (size * minScale < 11) problems.push(`${path}: size ${size} × minScale ${minScale} is under 11 pt`);
        if (size < 28 && minScale < 0.9) problems.push(`${path}: minScale ${minScale} under 0.9 for text under 28 pt`);
        if (size >= 28) {
          if (size > 48) problems.push(`${path}: hero of ${size} pt, at most 48`);
          const weight = (node.weight as string | undefined) ?? "regular";
          if (!(weight === "regular" || (weight === "semibold" && node.design === "rounded"))) {
            problems.push(`${path}: hero weight ${weight}${node.design ? ` ${node.design}` : ""}, use regular or rounded semibold`);
          }
        }
      }
    }
    const kids = childrenOf(node);
    if (stacks.has(node.type ?? "") && node.type !== "zstack") {
      const content = kids.filter(k => k.type !== "spacer");
      const lowest = Math.min(...content.map(k => (k.layoutPriority as number | undefined) ?? 0));
      kids.forEach((k, i) => {
        if (k.type === "spacer" && content.length && ((k.layoutPriority as number | undefined) ?? 0) >= lowest) {
          problems.push(`${path}.${i}: a spacer next to content needs a lower layoutPriority than its siblings (-1)`);
        }
      });
    }
    kids.forEach((k, i) => visit(k, `${path}.${i}`, onFill, color));
  };
  visit(root, family, ownBackground && family.startsWith("system"), undefined);
  return problems;
}

export function lintManifest(manifest: { widgets: Record<string, unknown> }): string[] {
  const ownBackground = manifest.widgets.background !== undefined;
  return Object.entries(manifest.widgets)
    .filter(([family]) => !widgetOptions.has(family))
    .flatMap(([family, root]) => lintWidget(family, root as Node, { ownBackground }));
}
