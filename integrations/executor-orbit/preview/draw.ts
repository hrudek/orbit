import catalog from "./catalog.json" with { type: "json" };
import { squareScales } from "../icons.js";
import { operand, template } from "./data.js";
import { contrast, painted, type Finding } from "./findings.js";
import { advance, ascent, decompress, glyphHeight, glyphs, interAdvance, width } from "./font.js";
import { align, type Box, type Fill, type Rect } from "./layout.js";
import { barPieces } from "./segments.js";
import { inside, mix, raster, type Paint, type RGB } from "./raster.js";

const palette: Record<string, string> = {
  primary: "#ffffff", secondary: "#a1a1aa", tertiary: "#62626b", white: "#ffffff", black: "#000000",
  red: "#ff453a", orange: "#ff9f0a", yellow: "#ffd60a", green: "#30d158", mint: "#66d4cf", teal: "#40c8e0",
  cyan: "#64d2ff", blue: "#0a84ff", indigo: "#5e5ce6", purple: "#bf5af2", pink: "#ff375f", brown: "#ac8e68", gray: "#8e8e93",
};
type Layer = { d: string; role: string; opacity: number };
const icons: Record<string, string> = catalog.icons;
const icon = (name: string): Record<string, Layer[]> => decompress(icons[name]);
const centerX = (r: Rect) => r.x + r.w / 2;
const centerY = (r: Rect) => r.y + r.h / 2;

export function draw(root: Box, bounds: Rect, background: Fill | undefined, tint: string,
                     findings: Finding[], accessory: boolean, circular: boolean) {
  const canvas = raster(bounds.w, bounds.h);
  const corner = circular ? bounds.w / 2 : accessory ? 0 : 22;
  const visible = (x: number, y: number) => inside(bounds, corner, x, y);
  function masked(box: Box, ink: { covered: number; hidden: number }) {
    if (ink.hidden / Math.max(1, ink.covered) > 0.01) findings.push({
      rule: "widget-mask", severity: "warning", path: box.path, maskedPixels: ink.hidden, inkPixels: ink.covered,
    });
  }
  const tally = () => ({ covered: 0, hidden: 0 });
  const add = (sum: { covered: number; hidden: number }, part: { covered: number; hidden: number }) => {
    sum.covered += part.covered;
    sum.hidden += part.hidden;
  };
  function color(name: string): RGB {
    const key = name === "tint" ? tint : name;
    const hex = palette[key] ?? key;
    const n = parseInt(hex.slice(1), 16);
    return [n >> 16, (n >> 8) & 255, n & 255];
  }
  function paint(fill: Fill, r: Rect): Paint {
    if (typeof fill === "string") return color(fill);
    const stops = fill.colors.map(color);
    const dx = fill.direction === "horizontal" || fill.direction === "diagonal" ? r.w : 0;
    const dy = fill.direction === "horizontal" ? 0 : r.h;
    return (x, y) => {
      const progress = ((x - r.x) * dx + (y - r.y) * dy) / (dx * dx + dy * dy);
      const n = Math.min(1, Math.max(0, progress)) * (stops.length - 1);
      return mix(stops[Math.floor(n)], stops[Math.ceil(n)], n % 1);
    };
  }
  const accent = color(tint);
  const backdrop: Paint = accessory ? color("black") : background ? paint(background, bounds)
    : (_, y) => mix([0, 0, 0], accent, 0.2 - y / bounds.h * 0.15);
  canvas.rect(bounds, 0, backdrop, 1);

  // The Lock Screen's vibrant mode shows each pixel's luminance as white over the backdrop.
  const seen = (rgb: RGB): RGB => {
    if (!accessory) return rgb;
    const white = 0.2126 * rgb[0] + 0.7152 * rgb[1] + 0.0722 * rgb[2];
    return [white, white, white];
  };
  function text(box: Box, fg: RGB, opacity: number) {
    const { font, lines, lineHeight } = box.text!;
    const { paths, scale } = glyphs(font);
    const r = box.content;
    const bold = ["bold", "heavy", "black"].includes(font.weight);
    const threshold = font.size >= (bold ? 14 : 18) ? 3 : 4.5;
    let ratio = 21;
    const ink = tally();
    lines.forEach((line, i) => {
      let x = r.x + align(box.node.alignment ?? "leading", "w") * (r.w - width(font, line));
      const y = r.y + i * lineHeight + font.size * ascent;
      for (const c of line) {
        const glyph = advance(font, c);
        if (c.trim()) {
          ratio = Math.min(ratio, contrast(seen(canvas.sample(x + glyph / 2, y)), seen(fg), opacity));
          const natural = interAdvance(font, c);
          add(ink, canvas.path(paths[c] ?? paths["?"], x + (glyph - natural) / 2, y, scale, -scale * glyphHeight(font.size), fg, opacity, visible));
        }
        x += glyph + (font.tracking ?? 0);
      }
    });
    masked(box, ink);
    if (ratio < threshold) findings.push({ rule: "low-contrast", severity: "warning", path: box.path, ratio, threshold });
  }
  function visit(box: Box, inherited: RGB, alpha: number) {
    const { node, content: r } = box;
    const fg = node.color ? color(node.color) : inherited;
    const opacity = alpha * (node.opacity ?? 1);
    if (!opacity) return;
    if (node.background) canvas.rect(box, node.cornerRadius ?? 0, paint(node.background, box), opacity);
    if (box.text) text(box, fg, opacity);
    if (node.type === "icon") {
      const drawn = [template(box.data, node.name!), node.fallback ?? "question", "question"].find((name) => Object.hasOwn(icons, name))!;
      const variants = icon(drawn);
      const layers = variants[node.weight ?? "regular"] ?? variants.regular ?? variants.fill;
      const k = node.matchSymbol !== true && Object.hasOwn(squareScales, drawn) ? squareScales[drawn] : 1;
      const ink = tally();
      for (const layer of layers) {
        const role = (node.colors as Record<string, string>)?.[layer.role];
        add(ink, canvas.path(layer.d, r.x + r.w * (1 - k) / 2, r.y + r.h * (1 - k) / 2, r.w * k / catalog.grid, r.h * k / catalog.grid,
          role ? color(role) : fg, layer.opacity * opacity, visible));
      }
      masked(box, ink);
    }
    if (node.type === "symbol") {
      canvas.rect(r, r.h / 4, fg, opacity * 0.32);
      canvas.rect({ x: r.x + r.w * 0.3, y: r.y + r.h * 0.3, w: r.w * 0.4, h: r.h * 0.4 }, r.h, fg, opacity);
    }
    if (node.type === "divider") canvas.rect(r, 0, fg, opacity * 0.35);
    if (node.type === "shape") {
      const shape = painted(box);
      const radius = node.shape === "rectangle" ? 0 : node.shape === "roundedRectangle" ? node.cornerRadius ?? 0 : Math.min(r.w, r.h) / 2;
      if (node.stroke) canvas.rect(shape, radius, color(node.stroke), opacity);
      const inset = node.stroke ? node.lineWidth ?? 1 : 0;
      const inner = { x: shape.x + inset, y: shape.y + inset, w: shape.w - 2 * inset, h: shape.h - 2 * inset };
      canvas.rect(inner, Math.max(0, radius - inset), node.fill ? paint(node.fill, shape) : fg, opacity);
    }
    if (node.type === "segmentedBar") {
      const segments = node.segments!, radius = node.cornerRadius ?? Infinity;
      const pieces = barPieces(segments, box.data, r.w, node.spacing, node.minLength);
      for (const { index, start, length } of pieces) {
        canvas.rect({ ...r, x: r.x + start, w: length }, 0, color(segments[index].color), opacity, (x, y) => inside(r, radius, x, y));
      }
      if (!pieces.length && node.track) canvas.rect(r, radius, color(node.track), opacity);
    }
    if (["progress", "ring", "gauge"].includes(node.type)) {
      const value = (key: string | number) => {
        const found = operand(box.data, key);
        return typeof found === "number" ? found : NaN;
      };
      const goal = value(node.goal!);
      const fraction = goal > 0 ? Math.max(0, Math.min(1, value(node.value!) / goal)) : 0;
      const ink = node.color ? fg : accent;
      if (node.type === "progress") {
        canvas.rect(r, 2, ink, opacity * 0.2);
        canvas.rect({ ...r, w: r.w * fraction }, 2, ink, opacity);
      } else {
        const inner = r.w / 2 - (node.lineWidth ?? (node.type === "gauge" ? 6 : 10));
        const ring = (x: number, y: number) => Math.hypot(x - centerX(r), y - centerY(r)) >= inner;
        canvas.rect(r, r.w / 2, ink, opacity * 0.2, ring);
        canvas.rect(r, r.w / 2, ink, opacity, (x, y) => ring(x, y) &&
          (Math.atan2(x - centerX(r), centerY(r) - y) / (2 * Math.PI) + 1) % 1 < fraction);
      }
    }
    for (const child of box.children) visit(child, fg, opacity);
  }
  visit(root, color("primary"), 1);
  if (canvas.exhausted()) findings.push({ rule: "draw-budget", severity: "warning", path: root.path });
  return canvas.png(corner);
}
