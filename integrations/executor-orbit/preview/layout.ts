import catalog from "./catalog.json" with { type: "json" };
import { ascent, fit, pointSize, type Category, type TextOptions } from "./font.js";
import { colorValue, plainText } from "../expression.js";
import { defaultTimeZone, formatOperand, operand, rawText, shown, template, withIndex, type Data } from "./data.js";
import { glyphNames, squareScales } from "../icons.js";
import { defaultHeight, type Segment } from "./segments.js";

export type Fill = string | { colors: string[]; direction?: string };
type Axes = boolean | "horizontal" | "vertical";
type Frame = {
  width?: number; height?: number; minWidth?: number; minHeight?: number;
  maxWidth?: number | "infinity"; maxHeight?: number | "infinity"; alignment?: string;
};
export type Node = TextOptions & {
  children?: Node[]; color?: string; background?: Fill; padding?: number; expand?: Axes;
  frame?: Frame; fixedSize?: Axes; layoutPriority?: number; offset?: { x?: number; y?: number }; opacity?: number;
  alignment?: string; spacing?: number; minLength?: number; text?: string; value?: string | number;
  goal?: string | number; format?: string; cases?: Record<string, Node>; default?: Node; missing?: Node;
  name?: string; fallback?: string; colors?: Record<string, string> | string[]; symbol?: string; matchSymbol?: boolean;
  shape?: string; fill?: Fill; stroke?: string; lineWidth?: number; cornerRadius?: number;
  when?: string; count?: number | string; columns?: number; direction?: string; rowSpacing?: number; item?: Node;
  segments?: Segment[]; height?: number; track?: string;
  /** A repeat item's data (with its index) and path. */
  scope?: Data; at?: string;
};
export type Rect = { x: number; y: number; w: number; h: number };
export type Box = Rect & {
  node: Node; path: string; children: Box[]; content: Rect; text?: ReturnType<typeof fit>; data: Data;
  /** An icon's ink as drawn, relative to `content`. */
  ink?: Rect;
  /** The first line's baseline below the top; none without text. */
  baseline?: number;
};
type Axis = "w" | "h";
type Proposal = Pick<Rect, Axis>;
type Measure = (proposal: Proposal) => Box;
const axes = (value: Axes | undefined, axis: Axis) => value === true || value === (axis === "w" ? "horizontal" : "vertical");
export function align(value: string | undefined, axis: Axis) {
  const label = value?.toLowerCase() ?? "";
  if (label.includes(axis === "w" ? "leading" : "top")) return 0;
  if (label.includes(axis === "w" ? "trailing" : "bottom")) return 1;
  return 0.5;
}
// SwiftUI's flexible frame on one axis: with both bounds it takes the clamped proposal, with only a
// maximum it grows to the proposal (or a larger child) up to that maximum, with only a minimum it
// keeps the child's size but at least the minimum.
function flexible(proposal: number, child: number, min?: number, max?: number) {
  const clamp = (n: number) => Math.min(max ?? Infinity, Math.max(min ?? 0, n));
  if (min === undefined && max === undefined) return child;
  if (min !== undefined && max !== undefined) return clamp(Number.isFinite(proposal) ? proposal : child);
  if (max !== undefined) return Math.min(max, Number.isFinite(proposal) ? Math.max(proposal, child) : child);
  return Math.max(min!, child);
}

// One axis of the app's modifier chain, innermost first: fixedSize, padding, the `expand` frame
// (maxWidth/maxHeight infinity), frame(width:height:), frame(min…max). Both frames align by
// `frame.alignment`.
function dimension(node: Node, axis: Axis, offered: number) {
  const f = node.frame ?? {};
  const fixed = axis === "w" ? f.width : f.height;
  const min = axis === "w" ? f.minWidth : f.minHeight;
  const maxValue = axis === "w" ? f.maxWidth : f.maxHeight;
  const max = maxValue === "infinity" ? Infinity : maxValue;
  const pad = node.padding ?? 0;
  const alignment = align(f.alignment, axis);
  const bounded = Number.isFinite(offered) && (min !== undefined || max !== undefined);
  const proposed = fixed ?? (bounded ? Math.min(max ?? Infinity, Math.max(min ?? 0, offered)) : offered);
  return {
    inner: axes(node.fixedSize, axis) ? Infinity : Math.max(0, proposed - 2 * pad),
    place(size: number) {
      const padded = size + 2 * pad;
      const expanded = axes(node.expand, axis) ? flexible(proposed, padded, undefined, Infinity) : padded;
      const framed = fixed ?? expanded;
      const outer = flexible(offered, framed, min, max);
      const origin = pad + (expanded - padded) / 2 + alignment * (framed - expanded) + alignment * (outer - framed);
      return { outer, origin };
    },
  };
}

const inks: Record<string, Record<string, number[]>> = catalog.ink;

// SF Symbol frame heights in em, measured from simulator renders (17 pt in an hour strip, 18 pt in a header).
const symbolHeights: [RegExp, number][] = [
  [/^cloud(\.fill)?$/, 0.9], [/^cloud\.sun/, 1.16], [/^cloud\.moon/, 1.01], [/^(sunset|sunrise)(\.fill)?$/, 1.26],
];

// Like SwiftUI, only the children with the highest layout priority size a ZStack.
const sizing = (priorities: number[]) => {
  const top = Math.max(...priorities);
  return (i: number) => priorities[i] === top;
};

function stack(node: Node, proposal: Proposal, measures: Measure[], priorities: number[]): Box[] {
  if (node.type === "zstack" || node.type === "switch") {
    const leads = sizing(priorities);
    const boxes: Box[] = [];
    measures.forEach((measure, i) => { if (leads(i)) boxes[i] = measure(proposal); });
    const led = boxes.filter(Boolean);
    const size = { w: Math.max(0, ...led.map(b => b.w)), h: Math.max(0, ...led.map(b => b.h)) };
    measures.forEach((measure, i) => { if (!leads(i)) boxes[i] = measure(size); });
    return boxes;
  }
  const axis = node.type === "hstack" ? "w" : "h";
  if (!Number.isFinite(proposal[axis]) || measures.length === 1) return measures.map(measure => measure(proposal));
  const items = measures.map((measure, i) => {
    const offer = (n: number) => measure({ ...proposal, [axis]: n });
    const min = offer(0)[axis];
    const flexibility = offer(10000)[axis] - min;
    return { offer, i, min, flexibility, priority: priorities[i] };
  }).sort((a, b) => b.priority - a.priority || a.flexibility - b.flexibility);
  let remaining = proposal[axis] - (node.spacing ?? 8) * (items.length - 1);
  const boxes: Box[] = [];
  for (let start = 0; start < items.length;) {
    let end = start + 1;
    while (end < items.length && items[end].priority === items[start].priority) end++;
    const reserve = items.slice(end).reduce((sum, item) => sum + item.min, 0);
    for (; start < end; start++) {
      const item = items[start];
      const share = Math.max(0, (remaining - reserve) / (end - start));
      // A child larger than its share is placed with its own size, like SwiftUI: a fixed sibling
      // that makes the child taller gives its texts that height too.
      const sized = item.offer(share);
      const box = sized[axis] > share ? item.offer(sized[axis]) : sized;
      boxes[item.i] = box;
      remaining -= box[axis];
    }
  }
  return boxes;
}

function position(node: Node, children: Box[], axis: Axis, priorities: number[]) {
  const along = node.type === (axis === "w" ? "hstack" : "vstack");
  const gap = node.spacing ?? 8;
  const leads = sizing(priorities);
  const size = along ? children.reduce((n, c) => n + c[axis], 0) + gap * Math.max(0, children.length - 1)
    : Math.max(0, ...children.filter((_, i) => node.type !== "zstack" || leads(i)).map(c => c[axis]));
  if (axis === "h" && node.type === "hstack" && node.alignment === "firstTextBaseline") {
    // Like SwiftUI, a child without text stands on the line with its bottom edge.
    const line = Math.max(0, ...children.map(c => c.baseline ?? c.h));
    for (const child of children) child.y = line - (child.baseline ?? child.h);
    return Math.max(0, ...children.map(c => c.y + c.h));
  }
  let cursor = 0;
  for (const child of children) {
    child[axis === "w" ? "x" : "y"] = along ? cursor : align(node.alignment, axis) * (size - child[axis]);
    cursor += child[axis] + gap;
  }
  return Math.max(0, size);
}

export function selected(node: Node, data: Data) {
  // A data key reads as its raw text, a computed value through the expression text(), like MiniAppNode.Switch.
  const key = node.value;
  let value: string | undefined;
  if (typeof key === "string" && key.startsWith("=")) {
    const found = operand(data, key);
    value = found === undefined ? undefined : plainText(found, defaultTimeZone);
  } else {
    value = key === undefined ? undefined : rawText(data, String(key));
  }
  if (value !== undefined && node.cases && Object.hasOwn(node.cases, value)) {
    return { child: node.cases[value], suffix: ".cases." + value };
  }
  if (value === undefined && node.missing) return { child: node.missing, suffix: ".missing" };
  return { child: node.default, suffix: ".default" };
}

// Like the app's MiniAppNode.resolvingColors: a computed color, background, fill, stroke, segment or track color takes its value when that is a
// color name or #RRGGBB, else the default.
function colored(node: Node, data: Data): Node {
  const computed = (value: unknown) => typeof value === "string" && value.startsWith("=");
  if (![node.color, node.background, node.fill, node.stroke, node.track, ...(node.segments ?? []).map((segment) => segment.color)].some(computed)) return node;
  const resolve = (value: string) => colorValue(operand(data, value));
  const result = { ...node };
  if (computed(node.color)) result.color = resolve(node.color!);
  if (computed(node.background)) result.background = resolve(node.background as string);
  if (computed(node.fill)) result.fill = resolve(node.fill as string);
  if (computed(node.stroke)) result.stroke = resolve(node.stroke!);
  if (computed(node.track)) result.track = resolve(node.track!);
  if (node.segments) result.segments = node.segments.map((segment) => (computed(segment.color) ? { ...segment, color: resolve(segment.color) ?? "tint" } : segment));
  return result;
}

export function repeatCount(node: Node, data: Data) {
  const count = operand(data, node.count);
  return typeof count === "number" ? Math.min(60, Math.max(0, Math.floor(count))) : 0;
}

// Like the app's RepeatView: a stack of the items, or a column of rows in which every cell keeps its place (cells
// after the last item and items whose `when` is false are invisible).
function expand(node: Node, path: string, data: Data): Node {
  const count = repeatCount(node, data);
  const item = (index: number): Node => ({ ...node.item!, scope: withIndex(data, index), at: `${path}.item[${index}]` });
  const { item: _, count: __, columns: given, direction, rowSpacing, ...stack } = node;
  // Like the app's Repeat.gridColumns: at most 60, none unless a whole number from 1.
  const columns = Number.isInteger(given) && given! >= 1 ? Math.min(60, given!) : undefined;
  if (!columns) {
    const items = Array.from({ length: count }, (_, i) => item(i)).filter((n) => shown(n.scope!, n.when));
    return { ...stack, type: direction === "vertical" ? "vstack" : "hstack", children: items };
  }
  const rows = Array.from({ length: Math.ceil(count / columns) }, (_, row): Node => ({
    type: "hstack", spacing: node.spacing, alignment: node.alignment, at: path,
    children: Array.from({ length: columns }, (_, column) => {
      const cell = item(row * columns + column);
      const visible = row * columns + column < count && shown(cell.scope!, cell.when);
      return { ...cell, when: undefined, opacity: visible ? cell.opacity : 0 };
    }),
  }));
  return { ...stack, type: "vstack", spacing: rowSpacing ?? node.spacing, children: rows };
}

export function layout(node: Node, path: string, data: Data, proposal: Proposal, category: Category = "large") {
  // A switch's own layoutPriority wraps the selected case's, which otherwise reaches the stack.
  const priority = (node: Node | undefined, data: Data): number =>
    node?.layoutPriority ?? (node?.type === "switch" ? priority(selected(node, node.scope ?? data).child, node.scope ?? data) : 0);
  function prepare(original: Node, at: string, parent: string, inherited: Data): Measure {
    const data = original.scope ?? inherited;
    const path = original.at ?? at;
    const expanded = original.type === "repeat" ? expand(original, path, data) : original;
    const kept = (expanded.children ?? []).map((child, i) => ({ child, i })).filter(({ child }) => shown(child.scope ?? data, child.when));
    const node = colored(expanded.children ? { ...expanded, children: kept.map(({ child }) => child) } : expanded, data);
    const children = kept.map(({ child, i }) => prepare(child, path + ".children[" + i + "]", node.type, data));
    const priorities = (node.children ?? []).map(child => priority(child, data));
    if (node.type === "switch") {
      const { child, suffix } = selected(node, data);
      if (child && shown(data, child.when)) {
        children.push(prepare(child, path + suffix, parent, data));
        priorities.push(0);
      }
    }
    if (node.type === "gauge") {
      const labels: Node[] = [];
      if (node.symbol) labels.push({ type: "symbol", name: node.symbol });
      if (node.text) labels.push({ type: "text", text: node.text, minScale: 0.5 });
      children.push(prepare({ type: "vstack", spacing: 0, children: labels }, path + ".label", node.type, data));
    }
    const label = node.type === "number" ? formatOperand(data, node.value, node.format ?? "number")
      : node.type === "text" ? template(data, node.text!) : "";
    const cache = new Map<string, Box>();
    return offered => {
      const horizontal = dimension(node, "w", offered.w), vertical = dimension(node, "h", offered.h);
      const w = horizontal.inner, h = vertical.inner;
      const key = offered.w + ":" + offered.h;
      const cached = cache.get(key);
      if (cached) return { ...cached };
      const width = Number.isFinite(w) ? w : 10, height = Number.isFinite(h) ? h : 10;
      let cw = 0, ch = 0, boxes: Box[] = [], text: Box["text"], ink: Rect | undefined, baseline: number | undefined;
      switch (node.type) {
        case "vstack": case "hstack": case "zstack": case "switch":
          boxes = stack(node, { w, h }, children, priorities);
          cw = position(node, boxes, "w", priorities);
          ch = position(node, boxes, "h", priorities);
          for (const box of boxes) if (box.baseline !== undefined) baseline = Math.min(baseline ?? Infinity, box.y + box.baseline);
          break;
        case "text": case "number":
          text = fit(node, label, w, h, category);
          cw = text.w; ch = text.h;
          baseline = text.font.size * ascent;
          break;
        case "spacer":
          if (parent !== "vstack") cw = Math.max(node.minLength ?? 8, Number.isFinite(w) ? w : 0);
          if (parent !== "hstack") ch = Math.max(node.minLength ?? 8, Number.isFinite(h) ? h : 0);
          break;
        case "divider":
          cw = parent === "hstack" ? 0.5 : width;
          ch = parent === "hstack" ? height : 0.5;
          break;
        case "shape": cw = width; ch = height; break;
        case "segmentedBar": cw = width; ch = node.height ?? defaultHeight; break;
        case "progress": cw = width; ch = 4; break;
        case "ring": cw = ch = node.size ?? Math.min(width, height); break;
        case "gauge": {
          // The accessoryCircularCapacity style draws a 58 pt ring (measured in a 76 pt circular widget).
          cw = ch = Math.min(width, height, 58);
          const inner = Math.max(0, cw - 16);
          const label = children[0]({ w: inner, h: inner });
          label.x = (cw - label.w) / 2;
          label.y = (ch - label.h) / 2;
          boxes = [label];
          break;
        }
        case "icon": {
          cw = ch = node.size ?? 17;
          const name = template(data, node.name ?? "");
          const drawn = Object.hasOwn(catalog.icons, name) ? name : node.fallback ?? "question";
          const requested = node.weight ?? "regular";
          const weight = glyphNames.has(drawn) ? "fill" : ["regular", "fill", "bold"].includes(requested) ? requested : "regular";
          const box = inks[drawn]?.[weight];
          const scale = cw / catalog.grid;
          const k = node.matchSymbol !== true && Object.hasOwn(squareScales, drawn) ? squareScales[drawn] : 1;
          const at = (v: number) => (catalog.grid / 2 + (v - catalog.grid / 2) * k) * scale;
          if (box) ink = { x: at(box[0]), y: at(box[1]), w: (box[2] - box[0]) * k * scale, h: (box[3] - box[1]) * k * scale };
          break;
        }
        case "symbol": {
          const name = template(data, node.name ?? "");
          const size = pointSize(node, category);
          cw = size;
          ch = size * (symbolHeights.find(([pattern]) => pattern.test(name))?.[1] ?? 1);
          // A symbol is centered on the capitals beside it, which are 0.705 em tall.
          baseline = ch / 2 + 0.3525 * size;
          break;
        }
      }
      const x = horizontal.place(cw), y = vertical.place(ch);
      const content = { x: x.origin, y: y.origin, w: cw, h: ch };
      const result = { x: 0, y: 0, w: x.outer, h: y.outer, content, text, ink, node, path, children: boxes, data,
        baseline: baseline === undefined ? undefined : content.y + baseline };
      cache.set(key, result);
      return { ...result };
    };
  }
  const root = prepare(shown(data, node.when) ? node : { type: "vstack", children: [] }, path, "", data)(proposal);
  root.x = (proposal.w - root.w) / 2;
  root.y = (proposal.h - root.h) / 2;
  return root;
}
