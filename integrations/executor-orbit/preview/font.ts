import { unzlibSync } from "fflate";
import inter from "./inter.json" with { type: "json" };

const weights: Record<string, keyof typeof inter> = {
  ultraLight: "Thin", thin: "ExtraLight", light: "Light", regular: "Regular", medium: "Medium",
  semibold: "SemiBold", bold: "Bold", heavy: "ExtraBold", black: "Black",
};
const sizes: Record<string, number> = {
  largeTitle: 34, title: 28, title2: 22, title3: 20, headline: 17, subheadline: 15,
  body: 17, callout: 16, footnote: 13, caption: 12, caption2: 11,
};
export type Font = { size: number; weight: string; design?: string; monospacedDigit?: boolean };
export type TextOptions = Partial<Font> & {
  type: string; style?: string; minScale?: number; lineLimit?: number;
};

export function decompress(value: string) {
  const bytes = Uint8Array.from(atob(value), c => c.charCodeAt(0));
  return JSON.parse(new TextDecoder().decode(unzlibSync(bytes)));
}

const outlines = new Map<string, Record<string, string>>();
export function glyphs(font: Font) {
  const face = inter[weights[font.weight]];
  if (!outlines.has(font.weight)) outlines.set(font.weight, decompress(face.paths));
  return { paths: outlines.get(font.weight)!, scale: font.size / face.em };
}

export function advance(font: Font, c: string) {
  const face = inter[weights[font.weight]];
  const widths: Record<string, number> = face.widths;
  const mono = font.design === "monospaced" || (font.monospacedDigit && /\d/.test(c));
  const units = mono ? widths["0"] : widths[c] ?? (c.codePointAt(0)! > 0x2fff ? face.em : widths["?"]);
  return units * font.size / face.em;
}

export function width(font: Font, text: string) {
  let total = 0;
  for (const c of text) total += advance(font, c);
  return total;
}

export function pointSize(node: TextOptions, dynamicScale: number) {
  return node.size ?? sizes[node.style ?? (node.type === "number" ? "title" : "body")] * dynamicScale;
}

function wrap(font: Font, text: string, available: number) {
  const lines: string[] = [];
  for (const paragraph of text.split("\n")) {
    let line = "", used = 0;
    for (const word of paragraph.split(/(\s+)/)) {
      if (used && used + width(font, word) > available && word.trim()) {
        lines.push(line.trimEnd());
        line = "";
        used = 0;
      }
      for (const c of word) {
        const w = advance(font, c);
        if (used && used + w > available) {
          if (!c.trim()) continue;
          lines.push(line);
          line = "";
          used = 0;
        }
        line += c;
        used += w;
      }
    }
    lines.push(line);
  }
  return lines;
}

export function fit(node: TextOptions, text: string, w: number, h: number, dynamicScale: number) {
  const number = node.type === "number";
  const size = pointSize(node, dynamicScale);
  const font: Font = {
    size, design: node.design, monospacedDigit: node.monospacedDigit ?? number,
    weight: node.weight ?? (number || (!node.size && node.style === "headline") ? "semibold" : "regular"),
  };
  const limit = node.lineLimit ?? (number ? 1 : Infinity);
  const minScale = node.minScale ?? (number ? 0.5 : 1);
  const paragraphs = text.split("\n");
  const widest = (lines: string[]) => lines.reduce((max, line) => Math.max(max, width(font, line)), 0);
  const natural = widest(paragraphs);
  const lineHeight = size * 1.2;
  const capacity = Math.min(limit, Math.max(1, Math.floor(h / lineHeight + 1e-6)));
  let scale = 1;
  const linesAt = (factor: number) => capacity === 1 ? paragraphs : wrap({ ...font, size: size * factor }, text, w);
  if (capacity === 1 && natural > w) scale = Math.max(minScale, w / natural);
  else if (minScale < 1 && linesAt(1).length > capacity) {
    let high = 1;
    scale = minScale;
    for (let i = 0; i < 10; i++) {
      const mid = (scale + high) / 2;
      if (linesAt(mid).length <= capacity) scale = mid;
      else high = mid;
    }
  }
  font.size *= scale;
  const all = linesAt(scale);
  const lines = all.slice(0, capacity);
  const last = lines.length - 1;
  const truncated = all.length > capacity || lines.some(line => width(font, line) > w + 0.01);
  if (truncated) {
    const chars = Array.from(lines[last]);
    let used = width(font, lines[last]) + advance(font, "…");
    while (chars.length && used > w) used -= advance(font, chars.pop()!);
    lines[last] = used <= w ? chars.join("").trimEnd() + "…" : "";
  }
  const measured = widest(lines);
  return { font, text, lines, lineHeight, natural, truncated, minScale, scale,
    w: truncated ? Math.min(w, natural) : measured, h: lines.length * lineHeight };
}
