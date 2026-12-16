import { encode } from "fast-png";
import svgpath from "svgpath";
import type { Rect } from "./layout.js";

export type RGB = [number, number, number];
export type Paint = RGB | ((x: number, y: number) => RGB);
const scale = 4;
const clamp = (n: number, upper: number) => Math.min(upper, Math.max(0, n));
export function mix(a: RGB, b: RGB, t: number): RGB {
  return [a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t];
}

export function inside(r: Rect, radius: number, x: number, y: number) {
  const corner = Math.min(radius, r.w / 2, r.h / 2);
  const dx = Math.abs(x - r.x - r.w / 2) - r.w / 2 + corner;
  const dy = Math.abs(y - r.y - r.h / 2) - r.h / 2 + corner;
  return Math.max(0, dx) ** 2 + Math.max(0, dy) ** 2 <= corner ** 2;
}

export function raster(width: number, height: number) {
  const stride = width * scale, rows = height * scale;
  const pixels = new Uint8ClampedArray(stride * rows * 3);
  const index = (x: number, y: number) => (y * stride + x) * 3;
  let budget = stride * rows * 16;
  function sample(x: number, y: number): RGB {
    const i = index(clamp(Math.floor(x * scale), stride - 1), clamp(Math.floor(y * scale), rows - 1));
    return [pixels[i], pixels[i + 1], pixels[i + 2]];
  }
  function put(x: number, y: number, color: RGB, opacity: number) {
    const i = index(x, y);
    for (let k = 0; k < 3; k++) pixels[i + k] += (color[k] - pixels[i + k]) * opacity;
  }
  function rect(r: Rect, radius: number, paint: Paint, opacity: number, mask?: (x: number, y: number) => boolean) {
    const startX = clamp(Math.round(r.x * scale), stride), endX = clamp(Math.round((r.x + r.w) * scale), stride);
    const startY = clamp(Math.round(r.y * scale), rows), endY = clamp(Math.round((r.y + r.h) * scale), rows);
    budget -= Math.max(0, endX - startX) * Math.max(0, endY - startY);
    if (budget < 0) return;
    for (let y = startY; y < endY; y++) {
      for (let x = startX; x < endX; x++) {
        const px = (x + 0.5) / scale, py = (y + 0.5) / scale;
        if ((!radius || inside(r, radius, px, py)) && (!mask || mask(px, py))) {
          put(x, y, typeof paint === "function" ? paint(px, py) : paint, opacity);
        }
      }
    }
  }

  function path(d: string, left: number, top: number, sx: number, sy: number, color: RGB, opacity: number,
                visible?: (x: number, y: number) => boolean) {
    let covered = 0, hidden = 0;
    const crossings = new Map<number, { x: number; delta: number }[]>();
    let x = 0, y = 0, startX = 0, startY = 0;
    function line(toX: number, toY: number) {
      const first = Math.max(0, Math.ceil(Math.min(y, toY) - 0.5));
      const end = Math.min(rows, Math.ceil(Math.max(y, toY) - 0.5));
      for (let row = first; row < end; row++) {
        if (!crossings.has(row)) crossings.set(row, []);
        crossings.get(row)!.push({ x: x + (row + 0.5 - y) * (toX - x) / (toY - y), delta: toY > y ? 1 : -1 });
      }
      x = toX;
      y = toY;
    }
    const segments = svgpath(d).abs().unshort().unarc().scale(sx, sy).translate(left, top).scale(scale);
    segments.iterate(s => {
      switch (s[0]) {
        case "M": line(startX, startY); x = startX = s[1]; y = startY = s[2]; break;
        case "L": line(s[1], s[2]); break;
        case "H": line(s[1], y); break;
        case "V": line(x, s[1]); break;
        case "Z": case "z": line(startX, startY); break;
        case "Q": case "C": {
          const a = x, b = y;
          for (let step = 1; step <= 12; step++) {
            const t = step / 12, u = 1 - t;
            if (s[0] === "Q") {
              line(u*u*a + 2*u*t*s[1] + t*t*s[3], u*u*b + 2*u*t*s[2] + t*t*s[4]);
            } else {
              line(u**3*a + 3*u*u*t*s[1] + 3*u*t*t*s[3] + t**3*s[5],
                   u**3*b + 3*u*u*t*s[2] + 3*u*t*t*s[4] + t**3*s[6]);
            }
          }
        }
      }
    });
    line(startX, startY);
    for (const [row, edges] of crossings) {
      let winding = 0, from = 0;
      for (const edge of edges.sort((a, b) => a.x - b.x)) {
        const to = clamp(Math.round(edge.x), stride);
        if (winding) for (let col = from; col < to; col++) {
          put(col, row, color, opacity);
          covered++;
          if (visible && !visible((col + 0.5) / scale, (row + 0.5) / scale)) hidden++;
        }
        winding += edge.delta;
        from = to;
      }
    }
    return { covered, hidden };
  }

  function png(radius: number) {
    const data = new Uint8Array(stride * rows);
    const bounds = { x: 0, y: 0, w: width, h: height };
    let i = 0;
    for (let y = 0; y < rows; y += 2) {
      for (let x = 0; x < stride; x += 2) {
        const a = index(x, y), b = index(x, y + 1);
        for (let k = 0; k < 3; k++) data[i++] = (pixels[a+k] + pixels[a+3+k] + pixels[b+k] + pixels[b+3+k]) / 4;
        data[i++] = inside(bounds, radius, (x + 1) / scale, (y + 1) / scale) ? 255 : 0;
      }
    }
    const bytes = encode({ width: stride / 2, height: rows / 2, data });
    let binary = "";
    for (let i = 0; i < bytes.length; i += 8192) binary += String.fromCharCode(...bytes.subarray(i, i + 8192));
    return { type: "image", mimeType: "image/png", data: btoa(binary) };
  }
  return { rect, path, sample, png, exhausted: () => budget < 0 };
}
