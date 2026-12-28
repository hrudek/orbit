// Renders the wallpapers into Orbit/Assets.xcassets/Wallpapers/ with headless Chromium (CHROME=/path to override).
// Usage: node scripts/wallpapers/export.mjs, or ONLY=<motif> for one motif.
import { writeFileSync, mkdirSync, readdirSync, existsSync, rmSync, mkdtempSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { execFileSync } from 'node:child_process';
import { homedir, tmpdir } from 'node:os';
import { horizon, dusk, bergsee, orbit, dunes, coast, aurora } from './wallpapers.mjs';

const here = dirname(fileURLToPath(import.meta.url));
const catalog = join(here, '..', '..', 'Orbit', 'Assets.xcassets', 'Wallpapers');
const SCALE = 3;
const MAX_KB = Number(process.env.MAX_KB || 600);

// JPEG chroma steps show in the dark gradients of these motifs at the usual 0.86.
const QUALITY = { horizon: 0.88, dusk: 0.88 };

const displays = [
  { key: 'outer', w: 402, h: 874, bergsee: { hy: 874 * 0.6, sunX: 0.74, sunH: 0.26, ampScale: 0.55 } },
  { key: 'inner', w: 1000, h: 704, bergsee: { hy: 704 * 0.62, sunX: 0.8, sunH: 0.64 } },
];
const motifs = {
  horizon: (w, h, night) => horizon(w, h, { night, scale: SCALE }),
  dusk: (w, h, night) => dusk(w, h, { night }),
  bergsee: (w, h, night, d) => bergsee(w, h, { night, ...d.bergsee }),
  orbit: (w, h, night) => orbit(w, h, { night }),
  dunes: (w, h, night) => dunes(w, h, { night }),
  coast: (w, h, night) => coast(w, h, { night }),
  aurora: (w, h, night) => aurora(w, h, { night }),
};

function findChrome() {
  if (process.env.CHROME) return process.env.CHROME;
  const base = join(homedir(), '.cache/ms-playwright');
  for (const d of readdirSync(base).filter((d) => d.startsWith('chromium_headless_shell-')).sort().reverse()) {
    const p = join(base, d, 'chrome-headless-shell-linux64/chrome-headless-shell');
    if (existsSync(p)) return p;
  }
  throw new Error('No Chrome found: set CHROME.');
}
const chrome = findChrome();
const scratch = mkdtempSync(join(tmpdir(), 'orbit-wallpapers-'));

function render(svg, W, H, quality, name) {
  const source = svg
    .replace('<svg class="wall"', '<svg xmlns="http://www.w3.org/2000/svg"')
    .replace(/ style="position:absolute;inset:0"/, '')
    .replace(/ width="\d+(\.\d+)?" height="\d+(\.\d+)?" viewBox/, ` width="${W}" height="${H}" viewBox`);
  const html = `<!DOCTYPE html><body><script>
const img = new Image();
img.onload = () => { const c = document.createElement('canvas'); c.width = ${W}; c.height = ${H};
  c.getContext('2d').drawImage(img, 0, 0, ${W}, ${H});
  const pre = document.createElement('pre'); pre.id = 'out'; pre.textContent = c.toDataURL('image/jpeg', ${quality}); document.body.appendChild(pre); };
img.src = 'data:image/svg+xml;base64,${Buffer.from(source).toString('base64')}';
</script></body>`;
  const page = join(scratch, `${name}.html`);
  writeFileSync(page, html);
  const dom = execFileSync(chrome, ['--no-sandbox', '--disable-gpu', '--virtual-time-budget=20000', '--dump-dom', `file://${page}`],
    { maxBuffer: 256 * 1024 * 1024 }).toString();
  const match = dom.match(/data:image\/jpeg;base64,([A-Za-z0-9+/=]+)/);
  if (!match) throw new Error(`Export failed: ${name}`);
  return Buffer.from(match[1], 'base64');
}

mkdirSync(catalog, { recursive: true });
writeFileSync(join(catalog, 'Contents.json'), JSON.stringify({ info: { author: 'xcode', version: 1 }, properties: { 'provides-namespace': false } }, null, 2) + '\n');
const only = process.env.ONLY;
for (const [motif, draw] of Object.entries(motifs)) {
  if (only && only !== motif) continue;
  for (const d of displays) {
    for (const night of [false, true]) {
      const name = `wallpaper-${motif}-${d.key}-${night ? 'night' : 'light'}`;
      const svg = draw(d.w, d.h, night, d);
      let quality = QUALITY[motif] ?? 0.86, jpg;
      for (;;) {
        jpg = render(svg, d.w * SCALE, d.h * SCALE, quality, name);
        if (jpg.length <= MAX_KB * 1024 || quality <= 0.5) break;
        quality = Math.round((quality - 0.06) * 100) / 100;
      }
      const set = join(catalog, `${name}.imageset`);
      rmSync(set, { recursive: true, force: true });
      mkdirSync(set);
      writeFileSync(join(set, `${name}.jpg`), jpg);
      writeFileSync(join(set, 'Contents.json'), JSON.stringify({
        images: [{ filename: `${name}.jpg`, idiom: 'universal', scale: '3x' }],
        info: { author: 'xcode', version: 1 },
      }, null, 2) + '\n');
      console.log(`${name}: ${Math.round(jpg.length / 1024)} KB at quality ${quality}`);
    }
  }
}
rmSync(scratch, { recursive: true, force: true });
