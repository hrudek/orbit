// Exportiert den Hintergrund „Bergsee“ als App-Assets nach docs/design/assets/.
// Je Modus (hell, nacht) und Display (outer = hochkant, inner = Duo innen):
// eine SVG-Quelle in Punkten und ein JPEG in @3x. Aufruf: node docs/design/mockups/export-assets.mjs
import { writeFileSync, mkdirSync, readdirSync, existsSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { execFileSync } from 'node:child_process';
import { homedir, tmpdir } from 'node:os';
import { bergsee } from './wallpapers.mjs';

const here = dirname(fileURLToPath(import.meta.url));
const out = join(here, '..', 'assets');
mkdirSync(out, { recursive: true });

// Gleiche Szenenparameter wie in den Mockups.
const targets = [
  { key: 'outer', w: 402, h: 874, opts: { hy: 874 * 0.6, sunX: 0.74, sunH: 0.26, ampScale: 0.55 } },
  { key: 'inner', w: 1000, h: 704, opts: { hy: 704 * 0.62, sunX: 0.8, sunH: 0.64 } },
];
const SCALE = 3, QUALITY = 0.88;

function findChrome() {
  if (process.env.CHROME) return process.env.CHROME;
  const base = join(homedir(), '.cache/ms-playwright');
  for (const d of readdirSync(base).filter((d) => d.startsWith('chromium_headless_shell-')).sort().reverse()) {
    const p = join(base, d, 'chrome-headless-shell-linux64/chrome-headless-shell');
    if (existsSync(p)) return p;
  }
  throw new Error('Kein Chrome gefunden: CHROME setzen.');
}
const chrome = findChrome();

for (const t of targets) {
  for (const night of [false, true]) {
    const name = `bergsee-${night ? 'nacht' : 'hell'}-${t.key}`;
    const svg = bergsee(t.w, t.h, { night, ...t.opts })
      .replace('<svg class="wall"', '<svg xmlns="http://www.w3.org/2000/svg"')
      .replace(/ style="position:absolute;inset:0"/, '');
    writeFileSync(join(out, `${name}.svg`), svg);
    // SVG im Browser auf ein Canvas zeichnen und als JPEG ausgeben.
    const W = t.w * SCALE, H = t.h * SCALE;
    const html = `<!DOCTYPE html><body><script>
const img = new Image();
img.onload = () => { const c = document.createElement('canvas'); c.width = ${W}; c.height = ${H};
  c.getContext('2d').drawImage(img, 0, 0, ${W}, ${H});
  const pre = document.createElement('pre'); pre.id = 'out'; pre.textContent = c.toDataURL('image/jpeg', ${QUALITY}); document.body.appendChild(pre); };
img.src = 'data:image/svg+xml;base64,${Buffer.from(svg.replace('<svg ', `<svg width="${W}" height="${H}" `).replace(/ width="\d+" height="\d+" viewBox/, ' viewBox')).toString('base64')}';
</script></body>`;
    const tmp = join(tmpdir(), `${name}.html`);
    writeFileSync(tmp, html);
    const dom = execFileSync(chrome, ['--no-sandbox', '--disable-gpu', '--virtual-time-budget=15000', '--dump-dom', `file://${tmp}`], { maxBuffer: 256 * 1024 * 1024 }).toString();
    const m = dom.match(/data:image\/jpeg;base64,([A-Za-z0-9+/=]+)/);
    if (!m) throw new Error(`Export fehlgeschlagen: ${name}`);
    writeFileSync(join(out, `${name}@3x.jpg`), Buffer.from(m[1], 'base64'));
    console.log(join(out, `${name}@3x.jpg`));
  }
}
