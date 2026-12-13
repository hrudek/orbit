// Erzeugt die Orbit-Mockups als eigenständige HTML-Dateien und rendert sie zu PNG.
// Aufruf: node docs/design/mockups/build.mjs [pfad/zu/chrome]
// Ohne Pfad wird CHROME oder Playwrights chrome-headless-shell im Cache genutzt.
import { writeFileSync, readdirSync, existsSync, mkdirSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { execFileSync } from 'node:child_process';
import { homedir } from 'node:os';
import { wallpapers, wallpaperBC, bergsee, altWalls, orbit } from './wallpapers.mjs';

const here = dirname(fileURLToPath(import.meta.url));
const pngDir = join(here, 'png');
mkdirSync(pngDir, { recursive: true });

const tint = {
  dark: { green: '#4ADE9B', blue: '#6FA8FF', cyan: '#5CCBF5', indigo: '#9B9BFF', orange: '#FFB35C', pink: '#FF7FB8', red: '#FF7070', accent: '#B9A6FF' },
  light: { green: '#17A56A', blue: '#2F6FE0', cyan: '#1592CC', indigo: '#5B55D6', orange: '#E07A12', pink: '#D9457F', red: '#E04848', accent: '#6A4DF0' },
};

const P = {
  search: '<circle cx="11" cy="11" r="6.5"/><path d="M16 16l4.5 4.5"/>',
  sparkle: '<path d="M11 3.5l1.7 4.8 4.8 1.7-4.8 1.7L11 16.5l-1.7-4.8L4.5 10l4.8-1.7z"/><path d="M18.5 15l.6 1.6 1.6.6-1.6.6-.6 1.6-.6-1.6-1.6-.6 1.6-.6z"/>',
  mic: '<rect x="9" y="3" width="6" height="11" rx="3"/><path d="M5.5 11a6.5 6.5 0 0 0 13 0M12 17.5V21"/>',
  walk: '<circle cx="13.5" cy="4.2" r="1.7"/><path d="M9 21l2.6-6.4M14.8 21l-.6-4.4-2.6-2.4.9-5.2M7.5 12.5l1.2-3.4 3.9-1.6 2.6 3.4 3 1"/>',
  plus: '<path d="M12 5v14M5 12h14"/>',
  grid: '<rect x="4" y="4" width="6.5" height="6.5" rx="2"/><rect x="13.5" y="4" width="6.5" height="6.5" rx="2"/><rect x="4" y="13.5" width="6.5" height="6.5" rx="2"/><rect x="13.5" y="13.5" width="6.5" height="6.5" rx="2"/>',
  back: '<path d="M14.5 5.5L8 12l6.5 6.5"/>',
  more: '<circle cx="6" cy="12" r="1.3" fill="currentColor"/><circle cx="12" cy="12" r="1.3" fill="currentColor"/><circle cx="18" cy="12" r="1.3" fill="currentColor"/>',
  home: '<path d="M4.5 11L12 4.5l7.5 6.5V19.5h-5v-5.5h-5v5.5h-5z"/>',
  watch: '<rect x="6.5" y="6.5" width="11" height="11" rx="3.2"/><path d="M9 6.5l.6-3.5h4.8l.6 3.5M9 17.5l.6 3.5h4.8l.6-3.5"/>',
  up: '<path d="M12 19V5.5M6.5 11L12 5.5 17.5 11"/>',
  widget: '<rect x="4" y="4" width="16" height="7" rx="2.2"/><rect x="4" y="13.5" width="7" height="6.5" rx="2.2"/><rect x="13.5" y="13.5" width="6.5" height="6.5" rx="2.2"/>',
  person: '<circle cx="12" cy="8.5" r="3.6"/><path d="M5 20c.8-3.6 3.6-5.5 7-5.5s6.2 1.9 7 5.5"/>',
  keyboard: '<rect x="2.5" y="6" width="19" height="12" rx="2.5"/><path d="M6 9.5h1M9.5 9.5h1M13 9.5h1M16.5 9.5h1M6 12.5h1M9.5 12.5h1M13 12.5h1M16.5 12.5h1M8 15.5h8"/>',
  sidebar: '<rect x="3" y="4.5" width="18" height="15" rx="3"/><path d="M9.5 4.5v15M5.5 8h1.5M5.5 11h1.5"/>',
  chevron: '<path d="M9.5 5.5L16 12l-6.5 6.5"/>',
  flash: '<path d="M9 3h6l-1 6h-4zM10 9h4v12h-4z"/>',
  sync: '<path d="M19.5 9A7.5 7.5 0 0 0 6 6.5L4.5 8M4.5 15A7.5 7.5 0 0 0 18 17.5L19.5 16"/><path d="M4.5 4v4h4M19.5 20v-4h-4"/>',
  gear: '<circle cx="12" cy="12" r="3"/><path d="M12 3.5v2.2M12 18.3v2.2M3.5 12h2.2M18.3 12h2.2M6 6l1.6 1.6M16.4 16.4L18 18M6 18l1.6-1.6M16.4 7.6L18 6"/>',
  close: '<path d="M6.5 6.5l11 11M17.5 6.5l-11 11"/>',
  logs: '<path d="M9 6.5h10.5M9 12h10.5M9 17.5h10.5"/><circle cx="5" cy="6.5" r=".9" fill="currentColor"/><circle cx="5" cy="12" r=".9" fill="currentColor"/><circle cx="5" cy="17.5" r=".9" fill="currentColor"/>',
  link: '<path d="M10.5 13.5a4 4 0 0 0 5.6 0l3-3a4 4 0 0 0-5.6-5.6l-1.2 1.2M13.5 10.5a4 4 0 0 0-5.6 0l-3 3a4 4 0 0 0 5.6 5.6l1.2-1.2"/>',
  heart: '<path d="M12 19.5s-7.5-4.4-7.5-9.8A4.2 4.2 0 0 1 12 7.3a4.2 4.2 0 0 1 7.5 2.4c0 5.4-7.5 9.8-7.5 9.8z"/>',
  moon: '<path d="M19 14.5A7.5 7.5 0 0 1 9.5 5a7.5 7.5 0 1 0 9.5 9.5z"/>',
  check: '<path d="M5.5 12.5l4 4L18.5 7.5"/>',
  photo: '<rect x="3.5" y="5" width="17" height="14" rx="3"/><circle cx="9" cy="10" r="1.8"/><path d="M20.5 16l-5-5-9 8"/>',
  camera: '<rect x="3.5" y="7" width="17" height="12.5" rx="3"/><circle cx="12" cy="13.2" r="3.4"/><path d="M8.5 7l1.4-2.5h4.2L15.5 7"/>',
};
const icon = (name, size = 20, sw = 1.8, extra = '') =>
  `<svg class="ic" width="${size}" height="${size}" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="${sw}" stroke-linecap="round" stroke-linejoin="round" ${extra}>${P[name]}</svg>`;

const logo = (size = 26, color = 'currentColor') => `
<svg width="${size}" height="${size}" viewBox="0 0 32 32" fill="none">
  <ellipse cx="16" cy="16" rx="14" ry="5.2" transform="rotate(-24 16 16)" stroke="${color}" stroke-width="1.6" opacity=".55"/>
  <circle cx="16" cy="16" r="7" fill="${color}"/>
  <circle cx="27.2" cy="11.4" r="2.2" fill="${color}"/>
</svg>`;

function rand(seed) { let s = seed; return () => (s = (s * 16807) % 2147483647) / 2147483647; }

function wallpaper(mode, w, h, { limb = 0.7, sunX = 0.68, orbit = true, stars = true, planet: withPlanet = true } = {}) {
  const dark = mode === 'dark';
  const r = Math.max(w, h) * 1.15;
  const ly = h * limb;
  const cy = ly + r;
  const cx = w * 0.5;
  const sky = dark
    ? [['0', '#060818'], ['.42', '#111538'], ['.66', '#2B2460'], ['.82', '#6B3F78'], ['1', '#D98A78']]
    : [['0', '#B7B6E6'], ['.38', '#D2C6EC'], ['.64', '#EECFDC'], ['.82', '#FBD8C2'], ['1', '#FFE9D2']];
  const planet = dark ? ['#191A45', '#0A0B22'] : ['#9A90D0', '#6A5FA8'];
  const rim = dark ? '#FFB896' : '#FFF3E6';
  const sun = dark ? '#FFC8A0' : '#FFF4DF';
  const rnd = rand(w * 7 + h);
  let starSvg = '';
  if (dark && stars) {
    for (let i = 0; i < Math.round((w * h) / 2600); i++) {
      const x = rnd() * w, y = rnd() * ly * 0.92, rr = 0.35 + rnd() * 0.9, o = 0.15 + rnd() * 0.65;
      starSvg += `<circle cx="${x.toFixed(1)}" cy="${y.toFixed(1)}" r="${rr.toFixed(2)}" fill="#fff" opacity="${o.toFixed(2)}"/>`;
    }
  }
  const haze = dark ? '' : `
    <ellipse cx="${w * 0.22}" cy="${ly * 0.55}" rx="${w * 0.5}" ry="${h * 0.05}" fill="#fff" opacity=".28" filter="url(#soft)"/>
    <ellipse cx="${w * 0.8}" cy="${ly * 0.78}" rx="${w * 0.45}" ry="${h * 0.035}" fill="#fff" opacity=".3" filter="url(#soft)"/>`;
  const ox = cx, oy = ly + h * 0.02, orx = w * 0.62, ory = Math.min(w, h) * 0.12, rot = -9;
  const orbitBack = orbit ? `
    <ellipse cx="${ox}" cy="${oy}" rx="${orx}" ry="${ory}" transform="rotate(${rot} ${ox} ${oy})" stroke="#fff" stroke-opacity="${dark ? .22 : .55}" stroke-width="1" fill="none"/>
    <ellipse cx="${ox}" cy="${oy}" rx="${orx * 1.45}" ry="${ory * 1.5}" transform="rotate(${rot} ${ox} ${oy})" stroke="#fff" stroke-opacity="${dark ? .1 : .3}" stroke-width="1" stroke-dasharray="2 6" fill="none"/>` : '';
  const orbitFront = orbit ? `
    <g clip-path="url(#front)">
      <ellipse cx="${ox}" cy="${oy}" rx="${orx}" ry="${ory}" transform="rotate(${rot} ${ox} ${oy})" stroke="#fff" stroke-opacity="${dark ? .3 : .6}" stroke-width="1.2" fill="none"/>
    </g>
    <g transform="rotate(${rot} ${ox} ${oy})">
      <circle cx="${ox - orx * 0.83}" cy="${oy - ory * 0.56}" r="9" fill="${sun}" opacity=".35" filter="url(#glow)"/>
      <circle cx="${ox - orx * 0.83}" cy="${oy - ory * 0.56}" r="3.2" fill="${dark ? '#F4ECFF' : '#fff'}"/>
    </g>` : '';
  return `
<svg class="wall" width="${w}" height="${h}" viewBox="0 0 ${w} ${h}" preserveAspectRatio="none" xmlns="http://www.w3.org/2000/svg">
  <defs>
    <linearGradient id="sky" x1="0" y1="0" x2="0" y2="${ly}" gradientUnits="userSpaceOnUse">
      ${sky.map(([o, c]) => `<stop offset="${o}" stop-color="${c}"/>`).join('')}
    </linearGradient>
    <radialGradient id="sunglow" cx="${w * sunX}" cy="${ly}" r="${Math.max(w, h) * 0.55}" gradientUnits="userSpaceOnUse">
      <stop offset="0" stop-color="${sun}" stop-opacity="${dark ? .75 : .95}"/>
      <stop offset=".25" stop-color="${sun}" stop-opacity="${dark ? .25 : .45}"/>
      <stop offset="1" stop-color="${sun}" stop-opacity="0"/>
    </radialGradient>
    <radialGradient id="planet" cx="${w * sunX}" cy="${ly}" r="${r * 0.9}" gradientUnits="userSpaceOnUse">
      <stop offset="0" stop-color="${planet[0]}"/><stop offset="1" stop-color="${planet[1]}"/>
    </radialGradient>
    <filter id="glow" x="-50%" y="-50%" width="200%" height="200%"><feGaussianBlur stdDeviation="8"/></filter>
    <filter id="soft" x="-50%" y="-50%" width="200%" height="200%"><feGaussianBlur stdDeviation="22"/></filter>
    <clipPath id="front"><rect x="0" y="${oy}" width="${w}" height="${h}"/></clipPath>
  </defs>
  <rect width="${w}" height="${h}" fill="url(#sky)"/>
  ${starSvg}${haze}
  <rect width="${w}" height="${h}" fill="url(#sunglow)"/>
  ${orbitBack}
  ${withPlanet ? `<circle cx="${cx}" cy="${cy}" r="${r}" fill="${rim}" opacity=".55" filter="url(#soft)"/>
  <circle cx="${cx}" cy="${cy}" r="${r}" fill="url(#planet)"/>
  <circle cx="${cx}" cy="${cy}" r="${r - 0.5}" fill="none" stroke="${rim}" stroke-width="1.4" opacity=".9"/>` : ''}
  ${orbitFront}
</svg>`;
}

const surface = { dark: '#0B0C22', light: '#F4F0F8' };

function calmBackdrop(mode, w, h, headerH, { sunX = 0.7, tintColor } = {}) {
  const fade = 'linear-gradient(#000 40%,transparent)';
  return `<div style="position:absolute;inset:0;background:${surface[mode]}"></div>
<div style="position:absolute;left:0;top:0;width:${w}px;height:${headerH}px;-webkit-mask-image:${fade};mask-image:${fade}">${wallpaper(mode, w, headerH, { limb: 1, sunX, orbit: false, planet: false })}</div>
${tintColor ? `<div style="position:absolute;left:0;top:0;width:${w}px;height:${headerH + 120}px;background:radial-gradient(80% 60% at 50% 25%,color-mix(in srgb,${tintColor} ${mode === 'dark' ? 30 : 22}%,transparent),transparent 75%)"></div>` : ''}`;
}

const css = `
*{box-sizing:border-box;margin:0;padding:0}
html,body{width:var(--w);height:var(--h);overflow:hidden;background:#000}
body{font-family:-apple-system,"SF Pro Text","Inter","Liberation Sans",sans-serif;-webkit-font-smoothing:antialiased;color:var(--label);letter-spacing:-.01em}
.num{font-family:"SF Pro Rounded","SF Pro Display","Inter","Liberation Sans",sans-serif;font-variant-numeric:tabular-nums;letter-spacing:-.02em}
.screen{position:relative;width:var(--w);height:var(--h);overflow:hidden}
.wall{position:absolute;inset:0}
.dark{--on-accent:#140F33;--label:#F6F3FF;--label2:rgba(236,232,255,.66);--label3:rgba(236,232,255,.42);--glass:rgba(255,255,255,.09);--glass-strong:rgba(30,28,70,.42);--edge:rgba(255,255,255,.16);--hi:rgba(255,255,255,.22);--shade:0 12px 32px rgba(4,4,24,.38);--track:rgba(255,255,255,.12);--key:rgba(255,255,255,.16);--key2:rgba(255,255,255,.08)}
.light{--on-accent:#fff;--label:#1C1836;--label2:rgba(28,24,54,.6);--label3:rgba(28,24,54,.38);--glass:rgba(255,255,255,.42);--glass-strong:rgba(255,255,255,.6);--edge:rgba(255,255,255,.75);--hi:rgba(255,255,255,.9);--shade:0 12px 32px rgba(60,40,110,.16);--track:rgba(28,24,54,.08)}
.glass{background:var(--glass);-webkit-backdrop-filter:blur(26px) saturate(170%);backdrop-filter:blur(26px) saturate(170%);border:1px solid var(--edge);box-shadow:inset 0 1px 0 var(--hi),var(--shade)}
.glass.strong{background:var(--glass-strong)}
.status{position:absolute;top:0;left:0;right:0;height:54px;display:flex;align-items:center;justify-content:space-between;padding:6px 34px 0 46px;font-weight:600;font-size:17px;z-index:5}
.status .r{display:flex;gap:7px;align-items:center}
.bars{display:flex;gap:2px;align-items:flex-end}.bars i{display:block;width:3px;background:currentColor;border-radius:1px}
.batt{width:26px;height:12.5px;border:1.2px solid currentColor;border-radius:4px;opacity:.9;padding:1.5px}.batt i{display:block;height:100%;width:72%;background:currentColor;border-radius:2px}
.homebar{position:absolute;bottom:8px;left:50%;width:140px;height:5px;margin-left:-70px;border-radius:3px;background:var(--label);opacity:.85;z-index:5}
.circle{display:flex;align-items:center;justify-content:center;border-radius:50%}
.badge{display:flex;align-items:center;justify-content:center;border-radius:50%;color:var(--t);background:color-mix(in srgb,var(--t) 20%,transparent);box-shadow:inset 0 0 0 1px color-mix(in srgb,var(--t) 38%,transparent);position:relative}
.cap{font-size:13px;font-weight:600;color:var(--label2);letter-spacing:.02em}
.sec{font-size:13px;font-weight:600;color:var(--label2);text-transform:uppercase;letter-spacing:.06em}
.tile{position:absolute;border-radius:26px;padding:14px 16px;overflow:hidden}
.tile .head{display:flex;align-items:center;gap:8px;font-size:15px;font-weight:600}
.tile .val{font-size:30px;font-weight:700;margin-top:10px;line-height:1}
.tile .val small{font-size:15px;font-weight:600;color:var(--label2);margin-left:4px;letter-spacing:0}
.tile .sub{font-size:13px;color:var(--label2);margin-top:5px}
.tile::before{content:"";position:absolute;inset:0;background:radial-gradient(120% 90% at 0% 0%,color-mix(in srgb,var(--t) 22%,transparent),transparent 60%);pointer-events:none}
.bar{height:8px;border-radius:4px;background:color-mix(in srgb,var(--t) 18%,transparent);overflow:hidden}
.bar i{display:block;height:100%;border-radius:4px;background:linear-gradient(90deg,color-mix(in srgb,var(--t) 75%,#fff),var(--t))}
.field{display:flex;align-items:center;gap:10px;border-radius:999px;padding:0 8px 0 18px;font-size:17px}
.field .ph{flex:1;min-width:0;color:var(--label2);white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.field{min-width:0}
.tile .sub{white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.spark{color:var(--accent)}
.caret{display:inline-block;width:2px;height:21px;background:var(--accent);vertical-align:-4px;margin-left:1px;border-radius:1px}
.mono{font-family:"SF Mono","JetBrains Mono","Liberation Mono",monospace;letter-spacing:0}
.idx,.kbd,.only-crisp{display:none}
.crisp .idx{display:block;position:absolute;top:15px;right:16px;font-family:"SF Mono","Liberation Mono",monospace;font-size:11px;color:var(--label3)}
.crisp .kbd{display:inline-flex;align-items:center;height:24px;padding:0 8px;border-radius:7px;border:1px solid var(--edge);font-family:"SF Mono","Liberation Mono",monospace;font-size:12px;color:var(--label2)}
.crisp .only-crisp{display:initial}
.crisp .sec,.crisp .cap{font-family:"SF Mono","Liberation Mono",monospace;font-size:11.5px;font-weight:500;letter-spacing:.08em;text-transform:uppercase}
.crisp.dark{--glass:rgba(10,10,28,.36);--edge:rgba(255,255,255,.13);--hi:rgba(255,255,255,.1);--shade:0 1px 0 rgba(0,0,0,.2)}
.crisp.light{--glass:rgba(255,255,255,.5);--edge:rgba(28,24,54,.1);--hi:rgba(255,255,255,.8);--shade:0 1px 0 rgba(60,40,110,.06)}
.crisp .tile{border-radius:20px}
.calm.dark .glass{background:rgba(255,255,255,.05)}
.calm.light .glass{background:rgba(255,255,255,.72)}
.crisp .tile::before{display:none}
.crisp .glass{-webkit-backdrop-filter:blur(20px) saturate(140%);backdrop-filter:blur(20px) saturate(140%)}
`;

const statusBar = (time = '20:41') => `
<div class="status"><span class="num">${time}</span><span class="r">
<span class="bars"><i style="height:5px"></i><i style="height:7px"></i><i style="height:9px"></i><i style="height:11px"></i></span>
<svg width="17" height="12" viewBox="0 0 17 12" fill="currentColor"><path d="M8.5 2.2c2.5 0 4.8 1 6.5 2.6l1.2-1.2A10.8 10.8 0 0 0 8.5.5 10.8 10.8 0 0 0 .8 3.6L2 4.8a9.2 9.2 0 0 1 6.5-2.6zm0 3.4c1.6 0 3 .6 4.1 1.6l1.2-1.2a7.6 7.6 0 0 0-10.6 0l1.2 1.2c1.1-1 2.5-1.6 4.1-1.6zm0 3.4c.7 0 1.3.3 1.8.7L8.5 11.5 6.7 9.7c.5-.4 1.1-.7 1.8-.7z"/></svg>
<span class="batt"><i></i></span></span></div>`;

let ringId = 0;
function ring(size, line, frac, color, { glow = true } = {}) {
  const id = `rg${ringId++}`;
  const r = (size - line) / 2, c = 2 * Math.PI * r, len = c * Math.min(frac, 1);
  return `<svg width="${size}" height="${size}" viewBox="0 0 ${size} ${size}" style="transform:rotate(-90deg);overflow:visible">
<defs><linearGradient id="${id}" x1="0" y1="1" x2="1" y2="0"><stop offset="0" stop-color="${color}"/><stop offset="1" stop-color="color-mix(in srgb, ${color} 60%, white)"/></linearGradient>
<filter id="${id}g" x="-30%" y="-30%" width="160%" height="160%"><feGaussianBlur stdDeviation="${line * 0.5}"/></filter></defs>
<circle cx="${size / 2}" cy="${size / 2}" r="${r}" fill="none" stroke="${color}" stroke-opacity=".16" stroke-width="${line}"/>
${glow ? `<circle cx="${size / 2}" cy="${size / 2}" r="${r}" fill="none" stroke="${color}" stroke-opacity=".45" stroke-width="${line}" stroke-dasharray="${len} ${c}" stroke-linecap="round" filter="url(#${id}g)"/>` : ''}
<circle cx="${size / 2}" cy="${size / 2}" r="${r}" fill="none" stroke="url(#${id})" stroke-width="${line}" stroke-dasharray="${len} ${c}" stroke-linecap="round"/>
</svg>`;
}

function page(name, w, h, mode, body, extraCss = '', crisp = true) {
  const t = tint[mode];
  const html = `<!DOCTYPE html>
<html lang="en"><head><meta charset="utf-8"><title>Orbit – ${name}</title>
<style>:root{--w:${w}px;--h:${h}px;--accent:${t.accent}}${css}${extraCss}</style></head>
<body class="${mode}${crisp ? ' crisp' : ''}"><div class="screen">${body}</div></body></html>`;
  writeFileSync(join(here, `${name}.html`), html);
  return { name, w, h };
}

const T = (mode) => tint[mode];

function stepsHero(mode, x, y, wd, ht, ringSize = 112) {
  const t = T(mode);
  return `<div class="tile glass" style="--t:${t.green};left:${x}px;top:${y}px;width:${wd}px;height:${ht}px;display:flex;gap:18px;align-items:center"><span class="idx">01</span>
  <div style="position:relative;width:${ringSize}px;height:${ringSize}px;flex:none">${ring(ringSize, 12, 0.684, t.green)}
    <div class="circle" style="position:absolute;inset:0;color:${t.green}">${icon('walk', 30, 2)}</div></div>
  <div style="flex:1;position:relative;min-width:0">
    <div class="head" style="color:var(--label2);font-size:14px">Schritte</div>
    <div class="val num" style="font-size:40px;margin-top:4px">6.843</div>
    <div class="sub">von 10.000 · Stand 20:38</div>
    <div class="bar" style="margin-top:12px"><i style="width:68.4%"></i></div>
  </div>
</div>`;
}

function newSlot(x, y, wd, ht, { vertical = false } = {}) {
  return `<div class="tile" style="left:${x}px;top:${y}px;width:${wd}px;height:${ht}px;border:1.5px dashed var(--label3);display:flex;${vertical ? 'flex-direction:column;justify-content:center;text-align:center;align-items:center;gap:8px' : 'align-items:center;gap:14px'}">
  <span class="circle" style="width:40px;height:40px;flex:none;background:color-mix(in srgb,var(--accent) 18%,transparent);color:var(--accent)">${icon('sparkle', 22, 1.8)}</span>
  <div><div style="font-size:16px;font-weight:600">Neue Mini-App</div>
  <div style="font-size:13px;color:var(--label2);margin-top:2px;line-height:1.35">Beschreib in Frag Orbit, was sie zeigen soll.</div></div>
</div>`;
}

const setup = [
  ['widget', 'Widgets', 'Schritte, Mini-App', 'BEREIT'],
  ['watch', 'Watch', 'Schritte als Komplikation', 'VERBUNDEN'],
  ['keyboard', 'Tastatur', 'In Einstellungen aktivieren', 'AUS'],
];
const statusColor = (mode, s) => (s === 'AUS' ? 'var(--label3)' : T(mode).green);

function setupList(mode, x, y, wd) {
  return `<div class="glass" style="position:absolute;left:${x}px;top:${y}px;width:${wd}px;border-radius:20px;padding:4px 0">
${setup.map(([ic, name, sub, st], i) => `<div style="display:flex;align-items:center;gap:12px;height:56px;padding:0 16px;${i ? 'border-top:1px solid var(--edge)' : ''}">
  <span style="color:var(--label2);display:flex">${icon(ic, 21)}</span>
  <div style="flex:1;min-width:0"><div style="font-size:16px;font-weight:600">${name}</div><div style="font-size:13px;color:var(--label2);white-space:nowrap;overflow:hidden;text-overflow:ellipsis">${sub}</div></div>
  <span class="mono" style="font-size:11px;letter-spacing:.06em;color:${statusColor(mode, st)}">${st}</span>
</div>`).join('')}</div>`;
}

function homeOuter(mode) {
  const w = 402, h = 874;
  const body = `<div class="calm ${mode}" style="position:absolute;inset:0">${calmBackdrop(mode, w, h, 400, { sunX: 0.72 })}
${statusBar()}
<div style="position:absolute;left:24px;right:24px;top:66px;display:flex;justify-content:space-between;align-items:center">
  <span class="cap" style="display:flex;align-items:center;gap:7px;color:var(--label)">${logo(20)}<span style="font-size:15px">Orbit</span></span>
  <span class="glass circle" style="width:38px;height:38px">${icon('person', 18)}</span>
</div>
<div style="position:absolute;left:0;right:0;top:116px;text-align:center">
  <div class="cap">SA 12.12. · NOCH 3.157 SCHRITTE</div>
  <div style="font-size:36px;font-weight:700;letter-spacing:-.025em;margin-top:4px">Guten Abend</div>
</div>
<div class="glass field" style="position:absolute;left:16px;right:16px;top:190px;height:52px"><span class="spark">${icon('sparkle', 20)}</span><span class="ph">Suchen, fragen, erstellen</span><span class="kbd" style="margin-right:2px">/</span><span class="circle" style="width:36px;height:36px;color:var(--label2)">${icon('mic', 19)}</span></div>
<div style="position:absolute;left:24px;right:24px;top:270px;display:flex;justify-content:space-between"><span class="sec"><span class="only-crisp">01 / </span>Mini-Apps</span><span class="cap">1</span></div>
${stepsHero(mode, 16, 294, 370, 140)}
${newSlot(16, 446, 370, 84)}
<div style="position:absolute;left:24px;right:24px;top:560px"><span class="sec"><span class="only-crisp">02 / </span>Einrichtung</span></div>
${setupList(mode, 16, 584, 370)}
<div class="mono" style="position:absolute;left:0;right:0;top:794px;text-align:center;font-size:11px;color:var(--label3)">VERSION 0.1.0 (1)</div>
<div class="homebar"></div></div>`;
  return page(`home-outer-${mode}`, w, h, mode, body);
}

function sideStatus() {
  const c = 'var(--label)';
  return `<div style="position:absolute;right:14px;top:22px;width:46px;display:flex;flex-direction:column;align-items:center;gap:12px;color:${c};z-index:5">
  <div style="width:44px;height:90px;border-radius:22px;background:#000;border:1px solid rgba(255,255,255,.12);display:flex;flex-direction:column;align-items:center;justify-content:space-around;padding:10px 0">
    <i style="width:10px;height:10px;border-radius:50%;background:#2a2a33"></i><i style="width:14px;height:14px;border-radius:50%;border:1.5px dashed #6aa9ff"></i></div>
  <svg width="16" height="16" viewBox="0 0 24 24" fill="currentColor"><path d="M21 3L3 10.5l7.5 2.4L13 21z"/></svg>
  <span class="num" style="font-size:16px;font-weight:700">20:41</span>
  <svg width="22" height="16" viewBox="0 0 17 12" fill="currentColor"><path d="M8.5 2.2c2.5 0 4.8 1 6.5 2.6l1.2-1.2A10.8 10.8 0 0 0 8.5.5 10.8 10.8 0 0 0 .8 3.6L2 4.8a9.2 9.2 0 0 1 6.5-2.6zm0 3.4c1.6 0 3 .6 4.1 1.6l1.2-1.2a7.6 7.6 0 0 0-10.6 0l1.2 1.2c1.1-1 2.5-1.6 4.1-1.6zm0 3.4c.7 0 1.3.3 1.8.7L8.5 11.5 6.7 9.7c.5-.4 1.1-.7 1.8-.7z"/></svg>
</div>`;
}

function inner(mode, { bc = false, wp } = {}) {
  const w = 1000, h = 704, t = T(mode);
  const side = 260, statusW = 64;
  const item = (ic, label, { sel = false, tc, right = '' } = {}) => `<div style="display:flex;align-items:center;gap:10px;height:40px;padding:0 10px;border-radius:12px;font-size:16px;${sel ? 'background:var(--glass-strong);font-weight:600;box-shadow:inset 0 0 0 1px var(--edge)' : ''}">
${tc ? `<span class="badge" style="--t:${tc};width:26px;height:26px">${icon(ic, 15, 2)}</span>` : `<span style="color:var(--label2);display:flex">${icon(ic, 20)}</span>`}<span style="flex:1">${label}</span>${right}</div>`;
  const mx = 10 + side + 16, mw = w - statusW - mx;
  const cw = 600, gx = mx + (mw - cw) / 2;
  const card = (x, [ic, name, sub, st]) => `<div class="tile glass" style="left:${x}px;top:528px;width:192px;height:104px">
<div class="head" style="font-size:15px"><span style="color:var(--label2);display:flex">${icon(ic, 19)}</span>${name}</div>
<div style="font-size:13px;color:var(--label2);margin-top:8px;line-height:1.35">${sub}</div>
<div class="mono" style="position:absolute;left:16px;bottom:12px;font-size:11px;letter-spacing:.06em;color:${statusColor(mode, st)}">${st}</div></div>`;
  const body = `<div class="${bc ? 'bc' : ''}" style="position:absolute;inset:0">${wp ? wallpaperBC(wp, w, h, { hy: h * 0.6, calmFrom: 0.42 }) : wallpaper(mode, w, h, { limb: 0.62, sunX: 0.66 })}
${sideStatus()}
<div class="glass strong" style="position:absolute;left:10px;top:12px;bottom:12px;width:${side}px;border-radius:28px;padding:16px 12px;display:flex;flex-direction:column;gap:2px">
  <div style="display:flex;align-items:center;gap:8px;padding:2px 8px 14px;font-size:20px;font-weight:700">${logo(24)}Orbit<span style="flex:1"></span><span class="glass circle" style="width:34px;height:34px;box-shadow:none">${icon('sidebar', 18)}</span></div>
  <div class="glass" style="height:40px;border-radius:12px;display:flex;align-items:center;gap:8px;padding:0 10px;color:var(--label2);font-size:15px;margin-bottom:10px;box-shadow:none">${icon('search', 17)}Suchen</div>
  ${item('home', 'Übersicht', { sel: true })}
  ${item('widget', 'Widgets')}
  ${item('watch', 'Watch', { right: `<i style="width:8px;height:8px;border-radius:50%;background:${t.green}"></i>` })}
  ${item('keyboard', 'Tastatur', { right: '<span class="mono" style="font-size:11px;color:var(--label3)">AUS</span>' })}
  <div class="sec" style="font-size:12px;padding:18px 10px 6px"><span class="only-crisp">01 / </span>Mini-Apps</div>
  ${item('walk', 'Schritte', { tc: t.green, right: '<span class="num" style="font-size:13px;color:var(--label2)">6.843</span>' })}
  <div style="display:flex;align-items:center;gap:10px;height:40px;padding:0 10px;font-size:16px;color:var(--label2)"><span class="spark" style="display:flex">${icon('plus', 20)}</span>Neue Mini-App</div>
  <div style="flex:1"></div>
  <div class="mono" style="font-size:11px;color:var(--label3);padding:0 10px">VERSION 0.1.0 (1)</div>
</div>
${bc ? `<div style="position:absolute;left:${mx}px;width:${mw}px;top:14px;display:flex;justify-content:space-between;align-items:center"><span style="display:flex;gap:4px">${['1', '2', '3', '4'].map((n, i) => `<span class="ws${i ? '' : ' on'}">${n}</span>`).join('')}</span><span class="mono" style="font-size:12px;color:var(--label2)">${wp ? wp.key : 'horizont · dämmerung'}</span></div>` : ''}
<div style="position:absolute;left:${mx}px;width:${mw}px;top:62px;text-align:center">
  <div class="num" style="font-size:86px;font-weight:700;letter-spacing:-.045em;line-height:1">20:41</div>
  <div style="font-size:17px;font-weight:600;color:var(--label2);margin-top:8px">Samstag, 12. Dezember · noch 3.157 Schritte</div>
</div>
<div class="glass field" style="position:absolute;left:${mx + (mw - 460) / 2}px;width:460px;top:206px;height:52px"><span class="spark">${icon('sparkle', 20)}</span><span class="ph">Frag Orbit oder erstelle eine Mini-App</span><span class="kbd" style="margin-right:8px">/</span></div>
<div class="sec" style="position:absolute;left:${gx + 4}px;top:290px"><span class="only-crisp">01 / </span>Mini-Apps</div>
${bc ? stepsHero(mode, gx, 314, 388, 150, 118).replace('class="tile glass"', 'class="tile glass focus"') : stepsHero(mode, gx, 314, 388, 150, 118)}
${newSlot(gx + 400, 314, 200, 150, { vertical: true })}
<div class="sec" style="position:absolute;left:${gx + 4}px;top:504px"><span class="only-crisp">02 / </span>Einrichtung</div>
${card(gx, setup[0])}${card(gx + 204, setup[1])}${card(gx + 408, setup[2])}`;
  return page(`home-inner-${bc ? 'bc-' : ''}${wp ? wp.key : mode}`, w, h, mode, body + '</div>', bc ? bcCss : '');
}

function steps(mode) {
  const w = 402, h = 874, t = T(mode);
  const body = `<div class="calm ${mode}" style="position:absolute;inset:0">${calmBackdrop(mode, w, h, 400, { tintColor: t.green })}
${statusBar()}
<div style="position:absolute;left:16px;right:16px;top:58px;display:flex;justify-content:space-between;align-items:center">
  <span class="glass circle" style="width:44px;height:44px">${icon('back', 22, 2)}</span>
  <span class="glass circle" style="width:44px;height:44px">${icon('more', 22)}</span>
</div>
<div style="position:absolute;left:24px;right:24px;top:116px">
  <div style="display:flex;align-items:center;gap:10px"><span class="badge" style="--t:${t.green};width:34px;height:34px">${icon('walk', 20, 2)}</span>
  <span style="font-size:34px;font-weight:700;letter-spacing:-.025em">Schritte</span></div>
  <div style="font-size:15px;color:var(--label2);margin-top:6px">Deine Schritte heute und dein Tagesziel.</div>
</div>
<div style="position:absolute;left:24px;right:24px;top:206px;display:flex;flex-direction:column;align-items:center;gap:28px">
  <div style="font-size:17px;font-weight:600;color:var(--label2)">Heute, Samstag</div>
  <div style="position:relative;width:240px;height:240px">${ring(240, 22, 0.684, t.green)}
    <div style="position:absolute;inset:0;display:flex;flex-direction:column;align-items:center;justify-content:center;gap:4px">
      <span style="color:${t.green}">${icon('walk', 30, 2)}</span>
      <span class="num" style="font-size:40px;font-weight:700">6.843</span>
      <span style="font-size:15px;color:var(--label2)">von 10.000</span>
    </div></div>
  <div style="align-self:stretch;display:flex;flex-direction:column;gap:8px">
    <div style="display:flex;justify-content:space-between;align-items:baseline"><span style="font-size:17px;font-weight:600">68 % vom Tagesziel</span><span style="font-size:13px;color:var(--label2)">Stand 20:38</span></div>
    <div class="bar" style="--t:${t.green}"><i style="width:68.4%"></i></div>
  </div>
</div>
<div class="glass" style="position:absolute;left:16px;right:16px;top:596px;border-radius:22px;padding:14px 16px;display:flex;gap:12px;align-items:center">
  <span class="badge" style="--t:${t.green};width:36px;height:36px">${icon('widget', 18, 1.8)}</span>
  <div style="flex:1"><div style="font-size:15px;font-weight:600">Als Widget &amp; auf der Watch</div><div style="font-size:13px;color:var(--label2)">Klein, Mittel, Sperrbildschirm, Komplikation</div></div>
  <span style="color:var(--label3)">${icon('chevron', 18)}</span>
</div>
<div style="position:absolute;left:16px;right:16px;bottom:32px;display:flex;gap:10px;align-items:center">
  <div class="glass field" style="height:54px;flex:1"><span class="spark">${icon('sparkle', 20)}</span><span class="ph">Schritte mit KI ändern …</span><span class="kbd" style="margin-right:8px">/</span></div>
</div>
<div class="homebar"></div></div>`;
  return page(`miniapp-steps-${mode}`, w, h, mode, body);
}

function command(mode) {
  const w = 402, h = 874, t = T(mode);
  const rows = ['qwertzuiopü', 'asdfghjklöä', 'yxcvbnm'];
  const kb = `<div style="position:absolute;left:0;right:0;bottom:0;height:300px;padding:10px 4px 0;background:${mode === 'dark' ? 'rgba(20,20,40,.55)' : 'rgba(235,232,245,.7)'};-webkit-backdrop-filter:blur(30px);backdrop-filter:blur(30px);border-top:1px solid var(--edge)">
  ${rows.map((r, i) => `<div style="display:flex;justify-content:center;gap:5px;margin-bottom:11px;">${i === 2 ? `<span class="key wide">${icon('up', 20, 2)}</span>` : ''}${[...r].map((k) => `<span class="key">${k}</span>`).join('')}${i === 2 ? `<span class="key wide">${icon('back', 20, 2)}</span>` : ''}</div>`).join('')}
  <div style="display:flex;gap:5px;padding:0 3px"><span class="key wide" style="width:88px">123</span><span class="key" style="flex:1;font-size:15px">Leerzeichen</span><span class="key wide" style="width:88px;background:var(--accent);color:var(--on-accent);font-size:15px">Los</span></div>
</div>`;
  const css = `.key{display:flex;align-items:center;justify-content:center;width:31.5px;height:43px;border-radius:9px;background:${mode === 'dark' ? 'rgba(255,255,255,.2)' : '#fff'};font-size:21px;box-shadow:0 1px 0 rgba(0,0,0,.25)}.key.wide{width:44px;background:${mode === 'dark' ? 'rgba(255,255,255,.1)' : 'rgba(255,255,255,.55)'};font-size:18px}`;
  const body = `<div class="calm ${mode}" style="position:absolute;inset:0">${calmBackdrop(mode, w, h, 400, { sunX: 0.72 })}
<div style="position:absolute;inset:0;background:${mode === 'dark' ? 'rgba(5,6,20,.35)' : 'rgba(244,240,248,.35)'}"></div>
${statusBar()}
<div style="position:absolute;left:16px;right:16px;top:62px;display:flex;gap:12px;align-items:center">
  <div class="glass field" style="height:52px;flex:1;border-color:color-mix(in srgb,var(--accent) 60%,transparent)"><span class="spark">${icon('sparkle', 20)}</span>
  <span style="flex:1;white-space:nowrap;overflow:hidden">Schritte nur als Prozent<span class="caret"></span></span>
  <span class="circle" style="width:36px;height:36px;background:var(--accent);color:var(--on-accent)">${icon('up', 20, 2.2)}</span></div>
  <span style="font-size:16px;color:var(--label2)">Abbrechen</span>
</div>
<div class="sec" style="position:absolute;left:24px;top:136px">Gefunden</div>
<div class="glass" style="position:absolute;left:16px;right:16px;top:158px;border-radius:20px;padding:12px 14px;display:flex;align-items:center;gap:12px">
  <span class="badge" style="--t:${t.green};width:34px;height:34px">${icon('walk', 18, 2)}</span>
  <div style="flex:1"><div style="font-size:16px;font-weight:600">Schritte</div><div style="font-size:13px;color:var(--label2)">Mini-App · 6.843 heute</div></div>
  <span style="color:var(--label3)">${icon('chevron', 18)}</span>
</div>
<div class="sec" style="position:absolute;left:24px;top:240px">Mit KI erstellen</div>
<div class="glass strong" style="position:absolute;left:16px;right:16px;top:264px;border-radius:26px;padding:14px;border:1px solid color-mix(in srgb,var(--accent) 55%,transparent)">
  <div style="display:flex;gap:14px;align-items:center">
    <div class="glass" style="--t:${t.blue};width:96px;height:96px;border-radius:20px;position:relative;flex:none;display:flex;align-items:center;justify-content:center;overflow:hidden">
      ${ring(78, 8, 0.684, t.blue, { glow: false })}
      <div style="position:absolute;inset:0;display:flex;flex-direction:column;align-items:center;justify-content:center"><span class="num" style="font-size:22px;font-weight:700">68 %</span><span style="font-size:11px;color:var(--label2)">Tagesziel</span></div>
    </div>
    <div style="flex:1">
      <div style="font-size:12px;font-weight:600;color:var(--accent);letter-spacing:.04em">ENTWURF</div>
      <div style="font-size:18px;font-weight:700;margin-top:2px">Schritte-Prozent</div>
      <div style="font-size:13px;color:var(--label2);margin-top:4px;line-height:1.35">Nur der Fortschritt zum Tagesziel, als Ring. Mit Sperrbildschirm-Widget.</div>
    </div>
  </div>
  <div style="display:flex;gap:6px;margin-top:12px;flex-wrap:nowrap">${['Grün wie Schritte', 'Mit Schrittzahl', 'Dickerer Ring'].map((c) => `<span class="glass" style="border-radius:999px;padding:5px 10px;font-size:12.5px;white-space:nowrap;box-shadow:none">${c}</span>`).join('')}</div>
  <div style="display:flex;gap:10px;margin-top:12px">
    <span class="glass" style="flex:1;border-radius:999px;height:44px;display:flex;align-items:center;justify-content:center;font-weight:600;box-shadow:none">Verwerfen</span>
    <span style="flex:1.4;border-radius:999px;height:44px;display:flex;align-items:center;justify-content:center;font-weight:600;background:var(--accent);color:var(--on-accent);gap:6px">${icon('plus', 18, 2.2)}Zu Orbit hinzufügen</span>
  </div>
</div>
<div class="only-crisp" style="position:absolute;left:16px;right:16px;top:500px"><div style="display:flex;gap:8px">${[['/neu', 'erstellen'], ['/widget', ''], ['/watch', '']].map(([k, d]) => `<span class="kbd" style="height:28px">${k}${d ? `<span style="color:var(--label3);margin-left:6px">${d}</span>` : ''}</span>`).join('')}</div></div>
${kb}
<div class="homebar"></div></div>`;
  return page(`command-ai-${mode}`, w, h, mode, body, css);
}

function widgets(mode) {
  const w = 402, h = 874, t = T(mode);
  const ghost = (x, y, label) => `<div style="position:absolute;left:${x}px;top:${y}px;width:64px;text-align:center"><div class="glass" style="width:64px;height:64px;border-radius:18px;box-shadow:none"></div><div style="font-size:11.5px;margin-top:5px;color:var(--label2)">${label}</div></div>`;
  const wbg = (tc) => `background:linear-gradient(160deg,color-mix(in srgb,${tc} 26%,rgba(18,18,44,.55)),rgba(14,14,36,.55));-webkit-backdrop-filter:blur(26px);backdrop-filter:blur(26px);border:1px solid var(--edge);box-shadow:inset 0 1px 0 var(--hi),var(--shade)`;
  const body = `${wallpaper(mode, w, h, { limb: 0.66, sunX: 0.3 })}
${statusBar('20:41')}
<div style="position:absolute;left:24px;top:70px;width:170px;height:170px;border-radius:26px;${wbg(t.green)}">
  <div style="position:absolute;inset:14px">${ring(142, 12, 0.684, t.green)}</div>
  <div style="position:absolute;inset:0;display:flex;flex-direction:column;align-items:center;justify-content:center;gap:2px">
    <span style="color:${t.green}">${icon('walk', 20, 2)}</span><span class="num" style="font-size:22px;font-weight:700">6.843</span><span style="font-size:11px;color:var(--label2)">Schritte</span></div>
</div>
<div style="position:absolute;left:208px;top:70px;width:170px;height:170px;border-radius:26px;padding:16px;display:flex;flex-direction:column;align-items:center;justify-content:center;text-align:center;gap:8px;${wbg(t.accent)}">
  <span style="color:var(--accent)">${logo(34)}</span>
  <div style="font-size:15px;font-weight:600">Mini-App</div>
  <div style="font-size:12px;color:var(--label2);line-height:1.3">Lange drücken,<br>um eine zu wählen</div>
</div>
<div style="position:absolute;left:24px;top:246px;width:170px;text-align:center;font-size:11.5px;color:var(--label2)">Orbit · Schritte</div>
<div style="position:absolute;left:208px;top:246px;width:170px;text-align:center;font-size:11.5px;color:var(--label2)">Orbit · Mini-App</div>
<div style="position:absolute;left:24px;top:276px;width:354px;height:170px;border-radius:26px;padding:16px;display:flex;gap:18px;align-items:center;${wbg(t.green)}">
  <div style="position:relative;width:120px;height:120px;flex:none">${ring(120, 12, 0.684, t.green)}<div class="circle" style="position:absolute;inset:0;color:${t.green}">${icon('walk', 30, 2)}</div></div>
  <div style="flex:1">
    <div style="font-size:14px;color:var(--label2)">Schritte heute</div>
    <div class="num" style="font-size:34px;font-weight:700">6.843</div>
    <div style="font-size:13px;color:var(--label2)">Ziel 10.000</div>
    <div class="bar" style="--t:${t.green};margin-top:10px"><i style="width:68.4%"></i></div>
    <div style="font-size:12px;color:var(--label2);margin-top:5px">68 % geschafft</div>
  </div>
</div>
<div style="position:absolute;left:24px;top:452px;width:354px;text-align:center;font-size:11.5px;color:var(--label2)">Orbit · Schritte</div>
<div style="position:absolute;left:24px;top:486px;width:64px;text-align:center">
  <div style="width:64px;height:64px;border-radius:18px;display:flex;align-items:center;justify-content:center;background:radial-gradient(circle at 70% 25%,#FFC8A0 0,#6B3F78 38%,#111538 75%);color:#fff;border:1px solid var(--edge)">${logo(38, '#fff')}</div>
  <div style="font-size:11.5px;margin-top:5px">Orbit</div></div>
${ghost(120, 486, 'Kalender')}${ghost(216, 486, 'Notizen')}${ghost(314, 486, 'Musik')}
<div class="glass" style="position:absolute;left:12px;right:12px;bottom:14px;height:92px;border-radius:34px;display:flex;align-items:center;justify-content:space-around;padding:0 10px">
  ${[0, 1, 2, 3].map(() => '<div style="width:62px;height:62px;border-radius:18px;background:var(--glass);border:1px solid var(--edge)"></div>').join('')}
</div>`;
  return page(`widgets-home-${mode}`, w, h, mode, body);
}

function lock(mode) {
  const w = 402, h = 874;
  const vib = 'rgba(255,255,255,.88)';
  const body = `${wallpaper(mode, w, h, { limb: 0.72, sunX: 0.62 })}
${statusBar('')}
<div style="position:absolute;left:0;right:0;top:78px;text-align:center;color:${vib}">
  <div style="font-size:19px;font-weight:600;display:flex;justify-content:center;gap:8px;align-items:center">Sa. 12. Dez. <span style="display:flex;align-items:center;gap:4px">${icon('walk', 17, 2.2)}<span class="num">6.843 Schritte</span></span></div>
  <div class="num" style="font-size:112px;font-weight:700;letter-spacing:-.04em;line-height:1;margin-top:2px">20:41</div>
</div>
<div style="position:absolute;left:0;right:0;top:252px;display:flex;justify-content:center;gap:14px;color:${vib}">
  <div style="position:relative;width:72px;height:72px;border-radius:50%;background:rgba(255,255,255,.14);-webkit-backdrop-filter:blur(16px);backdrop-filter:blur(16px)">
    <svg width="72" height="72" viewBox="0 0 72 72" style="position:absolute;inset:0"><path d="M18 56 A26 26 0 1 1 54 56" fill="none" stroke="rgba(255,255,255,.3)" stroke-width="6" stroke-linecap="round"/><path d="M18 56 A26 26 0 0 1 49.5 15.8" fill="none" stroke="#fff" stroke-width="6" stroke-linecap="round"/></svg>
    <div class="circle" style="position:absolute;inset:0">${icon('walk', 24, 2.2)}</div>
  </div>
  <div style="width:164px;height:72px;border-radius:18px;padding:9px 12px;background:rgba(255,255,255,.14);-webkit-backdrop-filter:blur(16px);backdrop-filter:blur(16px)">
    <div style="display:flex;gap:5px;align-items:center;font-size:15px;font-weight:700">${icon('walk', 15, 2.4)}Schritte</div>
    <div class="num" style="font-size:15px;margin-top:2px">6.843 / 10.000</div>
    <div style="height:6px;border-radius:3px;background:rgba(255,255,255,.3);margin-top:7px"><i style="display:block;height:100%;width:68%;border-radius:3px;background:#fff"></i></div>
  </div>
</div>
<div style="position:absolute;left:46px;right:46px;bottom:52px;display:flex;justify-content:space-between;color:#fff">
  <span class="circle" style="width:52px;height:52px;background:rgba(255,255,255,.16);-webkit-backdrop-filter:blur(16px);backdrop-filter:blur(16px)">${icon('flash', 22, 1.8)}</span>
  <span class="circle" style="width:52px;height:52px;background:rgba(255,255,255,.16);-webkit-backdrop-filter:blur(16px);backdrop-filter:blur(16px)">${icon('camera', 22, 1.8)}</span>
</div>
<div class="homebar" style="background:#fff"></div>`;
  return page(`lockscreen-${mode}`, w, h, mode, body);
}

function watch(mode) {
  const w = 900, h = 470, t = T('dark');
  const sw = 208, sh = 248;
  const caseBox = (x, label, inner) => `<div style="position:absolute;left:${x}px;top:96px;width:${sw + 28}px;height:${sh + 28}px;border-radius:62px;background:linear-gradient(145deg,#3a3a46,#16161d);box-shadow:0 30px 60px rgba(0,0,0,.5),inset 0 1px 0 rgba(255,255,255,.18);padding:14px">
<div style="position:relative;width:${sw}px;height:${sh}px;border-radius:48px;overflow:hidden;background:#000">${inner}</div>
<div style="position:absolute;right:-9px;top:66px;width:10px;height:44px;border-radius:5px;background:linear-gradient(90deg,#2a2a33,#55555f)"></div>
<div style="position:absolute;right:-5px;top:132px;width:6px;height:56px;border-radius:3px;background:#2a2a33"></div></div>
<div style="position:absolute;left:${x}px;width:${sw + 28}px;top:${96 + sh + 46}px;text-align:center;font-size:15px;color:var(--label2)">${label}</div>`;
  const app = `<div style="position:absolute;inset:0;background:radial-gradient(120% 60% at 50% 0%,color-mix(in srgb,${t.green} 35%,transparent),transparent 70%)"></div>
<div style="position:absolute;left:18px;right:18px;top:12px;display:flex;justify-content:space-between;font-size:15px;font-weight:600"><span style="color:${t.green}">Schritte</span><span class="num">20:41</span></div>
<div style="position:absolute;left:44px;top:42px;width:120px;height:120px">${ring(120, 13, 0.684, t.green)}
<div style="position:absolute;inset:0;display:flex;flex-direction:column;align-items:center;justify-content:center"><span style="color:${t.green}">${icon('walk', 20, 2.2)}</span><span class="num" style="font-size:26px;font-weight:700">6.843</span></div></div>
<div style="position:absolute;left:0;right:0;top:170px;text-align:center;font-size:14px;color:var(--label2)">68 % · Ziel 10.000</div>
<div style="position:absolute;left:12px;right:12px;bottom:12px;height:40px;border-radius:20px;background:rgba(255,255,255,.12);display:flex;align-items:center;justify-content:center;gap:6px;font-size:15px;font-weight:600">${icon('grid', 16)}Alle Mini-Apps</div>`;
  const face = `<svg width="${sw}" height="${sh}" style="position:absolute;inset:0"><defs><radialGradient id="wf" cx="70%" cy="100%" r="90%"><stop offset="0" stop-color="#8A4F7D" stop-opacity=".9"/><stop offset=".5" stop-color="#2B2460" stop-opacity=".6"/><stop offset="1" stop-color="#000" stop-opacity="0"/></radialGradient></defs>
<rect width="${sw}" height="${sh}" fill="url(#wf)"/><circle cx="${sw / 2}" cy="${sh + 250}" r="330" fill="#0A0B22" stroke="#FFB896" stroke-width="1.2"/>
<ellipse cx="${sw / 2}" cy="${sh - 70}" rx="140" ry="22" transform="rotate(-9 ${sw / 2} ${sh - 70})" fill="none" stroke="#fff" stroke-opacity=".25"/></svg>
<div style="position:absolute;left:14px;top:12px;width:46px;height:46px">${ring(46, 5, 0.684, t.green, { glow: false })}<div class="circle" style="position:absolute;inset:0;color:${t.green}">${icon('walk', 18, 2.2)}</div></div>
<div class="num" style="position:absolute;left:0;right:0;top:60px;text-align:center;font-size:64px;font-weight:700;letter-spacing:-.04em">20:41</div>
<div style="position:absolute;left:14px;right:14px;bottom:16px;border-radius:14px;padding:8px 10px;background:rgba(0,0,0,.35)">
  <div style="display:flex;gap:5px;align-items:center;font-size:13px;font-weight:700;color:${t.green}">${icon('walk', 13, 2.4)}Schritte</div>
  <div class="num" style="font-size:13px">6.843 / 10.000</div>
  <div style="height:5px;border-radius:3px;background:rgba(255,255,255,.2);margin-top:5px"><i style="display:block;height:100%;width:68%;border-radius:3px;background:${t.green}"></i></div>
</div>`;
  const body = `<div style="position:absolute;inset:0;background:radial-gradient(80% 90% at 50% 100%,#2B2460,#0B0C22 60%,#06071A)"></div>
<div style="position:absolute;left:0;right:0;top:36px;text-align:center;font-size:22px;font-weight:700">Orbit auf der Apple Watch</div>
${caseBox(150, 'Watch-App: Schritte', app)}${caseBox(514, 'Zifferblatt mit Komplikationen', face)}`;
  return page('watch-dark', w, h, 'dark', body);
}

const themes = {
  nacht: { label: 'Nacht', mode: 'dark', bg: '#13141c', pane: '#1a1b26', border: '#2b2f46', fg: '#c8d0f5', dim: '#6b7399', accent: '#7aa2f7', green: '#9ece6a', ring: '#3a405e' },
  glut: { label: 'Glut', mode: 'dark', bg: '#1b1c1d', pane: '#262626', border: '#3c3836', fg: '#ebdbb2', dim: '#968a78', accent: '#fe8019', green: '#b8bb26', ring: '#4a4440' },
  papier: { label: 'Papier', mode: 'light', bg: '#e9ebf1', pane: '#fbfbfd', border: '#cdd1dc', fg: '#3d3f58', dim: '#8a8da3', accent: '#7c3aed', green: '#2f9e44', ring: '#dfe2ea' },
};
const mono = '"SF Mono","JetBrains Mono","Liberation Mono",monospace';

function themeCss(th) {
  return `:root{--accent:${th.accent};--on-accent:${th.mode === 'dark' ? th.bg : '#fff'}}
body{font-family:${mono};letter-spacing:0;--label:${th.fg};--label2:${th.dim};--label3:color-mix(in srgb,${th.dim} 70%,${th.bg});--edge:${th.border}}
.pane{position:absolute;background:${th.pane};border:1.5px solid ${th.border};border-radius:10px;padding:12px 14px;overflow:hidden}
.pane.focus{border-color:${th.accent};box-shadow:0 0 0 3px color-mix(in srgb,${th.accent} 18%,transparent)}
.pt{display:flex;justify-content:space-between;font-size:12px;color:${th.dim}}
.pt b{color:${th.fg};font-weight:600}
.blocks{display:flex;gap:3px}.blocks i{flex:1;height:12px;border-radius:2px;background:${th.ring}}.blocks i.on{background:${th.green}}
.ws{display:inline-flex;align-items:center;justify-content:center;min-width:22px;height:20px;padding:0 6px;border-radius:5px;font-size:11.5px;color:${th.dim}}
.ws.on{background:${th.accent};color:${th.mode === 'dark' ? th.bg : '#fff'};font-weight:700}`;
}

function themeWall(th, w, h) {
  const cx = w * 0.92, cy = h * 0.9;
  const rings = [0.25, 0.42, 0.6, 0.8].map((f, i) => `<circle cx="${cx}" cy="${cy}" r="${Math.max(w, h) * f}" fill="none" stroke="${th.border}" stroke-width="1" ${i % 2 ? 'stroke-dasharray="2 7"' : ''}/>`).join('');
  return `<svg class="wall" width="${w}" height="${h}" viewBox="0 0 ${w} ${h}"><rect width="${w}" height="${h}" fill="${th.bg}"/>${rings}
<circle cx="${cx - Math.max(w, h) * 0.42 * 0.8}" cy="${cy - Math.max(w, h) * 0.42 * 0.6}" r="4" fill="${th.accent}"/></svg>`;
}

const blocks = (n, on) => `<div class="blocks">${Array.from({ length: n }, (_, i) => `<i class="${i < on ? 'on' : ''}"></i>`).join('')}</div>`;
const sections = ['übersicht', 'widgets', 'watch', 'tastatur'];
const setupC = [['widgets', 'schritte, mini-app', 'bereit'], ['watch', 'komplikation', 'verbunden'], ['tastatur', 'in einstellungen', 'aus']];
const setupDetail = [['schritte · klein, mittel', 'mini-app · klein, mittel', 'sperrbildschirm · rund, eckig, zeile'], ['app · schritte', 'komplikation · ring', 'zuletzt synchron 20:38'], ['einstellungen › allgemein', '› tastatur › orbit', 'dann hier: aktiv']];

function swatches(sel, size = 14) {
  return Object.entries(themes).map(([k, th]) => `<span style="display:inline-flex;align-items:center;gap:6px;font-size:12px;color:${k === sel ? 'var(--label)' : 'var(--label2)'}"><i style="width:${size}px;height:${size}px;border-radius:4px;background:linear-gradient(135deg,${th.bg} 50%,${th.accent} 50%);border:1.5px solid ${k === sel ? 'var(--accent)' : 'var(--edge)'}"></i>${th.label.toLowerCase()}</span>`).join('');
}

function homeOuterC(key) {
  const th = themes[key], w = 402, h = 874, g = 8;
  const W = w - 2 * g;
  const body = `${themeWall(th, w, h)}
${statusBar()}
<div style="position:absolute;left:${g}px;right:${g}px;top:54px;height:30px;display:flex;align-items:center;justify-content:space-between;padding:0 6px">
  <span style="display:flex;gap:4px">${sections.map((s, i) => `<span class="ws${i ? '' : ' on'}">${i + 1}</span>`).join('')}</span>
  <span style="font-size:11.5px;color:var(--label2)">${th.label.toLowerCase()} · sa 12.12.</span>
</div>
<div style="position:absolute;left:${g + 6}px;top:96px">
  <div style="font-size:24px;font-weight:700;letter-spacing:-.02em">guten abend.</div>
  <div style="font-size:12.5px;color:var(--label2);margin-top:4px">noch 3.157 schritte bis zum ziel</div>
</div>
<div class="pane focus" style="left:${g}px;top:162px;width:${W}px;height:236px;--t:${th.green}">
  <div class="pt"><b>01 schritte</b><span>health.steps</span></div>
  <div style="display:flex;align-items:flex-end;gap:12px;margin-top:30px">
    <span style="font-size:56px;font-weight:700;line-height:.9;letter-spacing:-.03em">6.843</span>
    <span style="font-size:14px;color:var(--label2);padding-bottom:4px">/ 10.000</span>
  </div>
  <div style="margin-top:34px">${blocks(20, 14)}</div>
  <div class="pt" style="margin-top:10px"><span style="color:${th.green}">68 % vom tagesziel</span><span>stand 20:38</span></div>
</div>
<div class="pane" style="left:${g}px;top:406px;width:${W}px;height:72px;border-style:dashed;display:flex;align-items:center;gap:12px">
  <span style="color:var(--accent);display:flex">${icon('plus', 22, 2)}</span>
  <div style="flex:1"><div style="font-size:14px;font-weight:600">neue mini-app</div><div style="font-size:12px;color:var(--label2)">beschreib sie im launcher</div></div>
  <span class="kbd" style="display:inline-flex;height:24px;padding:0 8px;border:1px solid var(--edge);border-radius:6px;align-items:center;font-size:12px;color:var(--label2)">/neu</span>
</div>
${setupC.map(([n, sub, st], i) => {
    const pw = (W - 2 * g) / 3;
    return `<div class="pane" style="left:${g + i * (pw + g)}px;top:486px;width:${pw}px;height:110px">
  <div class="pt"><b>0${i + 2} ${n}</b></div>
  <div style="font-size:11.5px;color:var(--label2);margin-top:8px;line-height:1.35">${sub}</div>
  <div style="position:absolute;left:14px;bottom:11px;font-size:11px;letter-spacing:.04em;color:${st === 'aus' ? 'var(--label3)' : th.green}">● ${st}</div></div>`;
  }).join('')}
<div class="pane" style="left:${g}px;top:604px;width:${W}px;height:78px">
  <div class="pt"><b>thema</b><span>änderbar mit /thema</span></div>
  <div style="display:flex;gap:18px;margin-top:14px">${swatches(key)}</div>
</div>
<div class="pane" style="left:${g}px;top:690px;width:${W}px;height:52px;display:flex;align-items:center;gap:10px;border-color:var(--accent)">
  <span style="color:var(--accent);font-weight:700;font-size:18px">›</span>
  <span style="flex:1;font-size:15px;color:var(--label2)">suchen, fragen, erstellen<i style="display:inline-block;width:9px;height:17px;background:var(--accent);vertical-align:-3px;margin-left:4px;opacity:.85"></i></span>
  <span style="color:var(--label2);display:flex">${icon('mic', 18)}</span>
</div>
<div class="mono" style="position:absolute;left:0;right:0;top:790px;text-align:center;font-size:11px;color:var(--label3)">v0.1.0 (1)</div>
<div class="homebar"></div>`;
  return page(`home-outer-c-${key}`, w, h, th.mode, body, themeCss(th), false);
}

function homeInnerC(key) {
  const th = themes[key], w = 1000, h = 704, g = 8;
  const right = w - 64 - g, side = 232, mx = g + side + g, mw = right - mx;
  const pw = (mw - 2 * g) / 3;
  const body = `${themeWall(th, w, h)}
${sideStatus()}
<div class="pane" style="left:${g}px;top:${g}px;width:${side}px;bottom:${g}px;display:flex;flex-direction:column;gap:4px">
  <div style="display:flex;align-items:center;gap:8px;font-size:16px;font-weight:700;padding:2px 0 12px">${logo(20)}orbit</div>
  ${sections.map((s, i) => `<div style="display:flex;align-items:center;gap:10px;height:34px;padding:0 8px;border-radius:7px;font-size:14px;${i ? '' : `background:color-mix(in srgb,${th.accent} 16%,transparent);color:var(--label);font-weight:600`}"><span style="color:var(--label3);width:12px">${i + 1}</span>${s}${s === 'watch' ? `<span style="flex:1"></span><i style="width:7px;height:7px;border-radius:50%;background:${th.green}"></i>` : ''}${s === 'tastatur' ? '<span style="flex:1"></span><span style="font-size:11px;color:var(--label3)">aus</span>' : ''}</div>`).join('')}
  <div style="font-size:11px;color:var(--label3);padding:16px 8px 6px;letter-spacing:.06em">MINI-APPS</div>
  <div style="display:flex;align-items:center;gap:10px;height:34px;padding:0 8px;font-size:14px"><span style="color:${th.green};display:flex">${icon('walk', 17, 2)}</span>schritte<span style="flex:1"></span><span style="color:var(--label2);font-size:12px">6.843</span></div>
  <div style="display:flex;align-items:center;gap:10px;height:34px;padding:0 8px;font-size:14px;color:var(--label2)"><span style="color:var(--accent);display:flex">${icon('plus', 17, 2)}</span>neu</div>
  <div style="flex:1"></div>
  <div style="font-size:11px;color:var(--label3);padding:0 8px 8px;letter-spacing:.06em">THEMA</div>
  <div style="display:flex;flex-direction:column;gap:8px;padding:0 8px 12px">${swatches(key, 12)}</div>
  <div style="font-size:11px;color:var(--label3);padding:0 8px">v0.1.0 (1)</div>
</div>
<div class="pane" style="left:${mx}px;top:${g}px;width:${mw}px;height:34px;padding:0 10px;display:flex;align-items:center;justify-content:space-between">
  <span style="display:flex;gap:4px">${sections.map((s, i) => `<span class="ws${i ? '' : ' on'}">${i + 1}</span>`).join('')}</span>
  <span style="font-size:12px;color:var(--label2)">sa 12.12. · 20:41 · noch 3.157 schritte</span>
</div>
<div class="pane" style="left:${mx}px;top:50px;width:${mw}px;height:52px;display:flex;align-items:center;gap:10px;border-color:var(--accent)">
  <span style="color:var(--accent);font-weight:700;font-size:18px">›</span>
  <span style="flex:1;font-size:15px;color:var(--label2)">frag orbit oder erstelle eine mini-app<i style="display:inline-block;width:9px;height:17px;background:var(--accent);vertical-align:-3px;margin-left:4px;opacity:.85"></i></span>
  <span style="font-size:12px;color:var(--label3)">/neu · /thema · /watch</span>
</div>
<div class="pane focus" style="left:${mx}px;top:110px;width:${mw - 232}px;height:300px">
  <div class="pt"><b>01 schritte</b><span>health.steps</span></div>
  <div style="display:flex;align-items:center;gap:28px;margin-top:22px">
    <div style="position:relative;width:170px;height:170px;flex:none">${ring(170, 14, 0.684, th.green, { glow: false })}
      <div class="circle" style="position:absolute;inset:0;color:${th.green}">${icon('walk', 34, 2)}</div></div>
    <div style="flex:1">
      <div style="font-size:60px;font-weight:700;line-height:.9;letter-spacing:-.03em">6.843</div>
      <div style="font-size:14px;color:var(--label2);margin-top:8px">von 10.000</div>
      <div style="margin-top:22px">${blocks(16, 11)}</div>
      <div class="pt" style="margin-top:10px"><span style="color:${th.green}">68 %</span><span>stand 20:38</span></div>
    </div>
  </div>
</div>
<div class="pane" style="left:${right - 224}px;top:110px;width:224px;height:300px;border-style:dashed;display:flex;flex-direction:column;justify-content:center;align-items:center;text-align:center;gap:10px">
  <span style="color:var(--accent);display:flex">${icon('plus', 30, 2)}</span>
  <div style="font-size:15px;font-weight:600">neue mini-app</div>
  <div style="font-size:12px;color:var(--label2);line-height:1.4">beschreib im launcher,<br>was sie zeigen soll</div>
  <span style="height:24px;padding:0 8px;border:1px solid var(--edge);border-radius:6px;display:inline-flex;align-items:center;font-size:12px;color:var(--label2)">/neu</span>
</div>
${setupC.map(([n, sub, st], i) => `<div class="pane" style="left:${mx + i * (pw + g)}px;top:418px;width:${pw}px;height:${h - 418 - g}px">
  <div class="pt"><b>0${i + 2} ${n}</b><span>${i + 2}</span></div>
  <div style="font-size:13px;color:var(--label2);margin-top:10px">${sub}</div>
  <div style="margin-top:18px;display:flex;flex-direction:column;gap:9px;font-size:12px;color:var(--label3)">${setupDetail[i].map((l) => `<span>${l}</span>`).join('')}</div>
  <div style="position:absolute;left:14px;bottom:14px;font-size:12px;letter-spacing:.04em;color:${st === 'aus' ? 'var(--label3)' : th.green}">● ${st}</div></div>`).join('')}`;
  return page(`home-inner-c-${key}`, w, h, th.mode, body, themeCss(th), false);
}

const bcCss = `.bc .glass{background:rgba(12,12,30,.78);border:1.5px solid rgba(255,255,255,.14);border-radius:12px;box-shadow:none;-webkit-backdrop-filter:blur(14px);backdrop-filter:blur(14px)}
.calm.bc.wpx .glass{background:rgba(10,10,24,.6)}
.bc .tile{border-radius:12px}.bc .field{border-radius:12px}.bc .ph{font-size:14.5px}
.bc .focus{border-color:var(--accent)!important;box-shadow:0 0 0 3px color-mix(in srgb,var(--accent) 20%,transparent)!important}
.bc,.bc .head,.bc .sub,.bc .ph{font-family:${mono};letter-spacing:0}
.bc .val{font-family:${mono};letter-spacing:-.03em}
.ws{display:inline-flex;align-items:center;justify-content:center;min-width:22px;height:20px;padding:0 6px;border-radius:5px;font-size:11.5px;color:var(--label2);font-family:${mono}}
.ws.on{background:var(--accent);color:var(--on-accent);font-weight:700}`;

function homeOuterBC(wp) {
  const mode = 'dark', w = 402, h = 874, g = 8, W = w - 2 * g;
  const body = `<div class="calm dark bc${wp ? ' wpx' : ''}" style="position:absolute;inset:0">${wp ? wallpaperBC(wp, w, h, { hy: h * 0.3, calmFrom: 0.27 }) : calmBackdrop(mode, w, h, 400, { sunX: 0.72 })}
${statusBar()}
<div style="position:absolute;left:${g}px;right:${g}px;top:54px;height:30px;display:flex;align-items:center;justify-content:space-between;padding:0 6px">
  <span style="display:flex;gap:4px">${sections.map((s, i) => `<span class="ws${i ? '' : ' on'}">${i + 1}</span>`).join('')}</span>
  <span class="mono" style="font-size:11.5px;color:var(--label2)">${wp ? wp.key : 'horizont'} · sa 12.12.</span>
</div>
<div style="position:absolute;left:0;right:0;top:104px;text-align:center">
  <div class="mono" style="font-size:12px;color:var(--label2);letter-spacing:.06em">NOCH 3.157 SCHRITTE</div>
  <div style="font-size:34px;font-weight:700;letter-spacing:-.025em;margin-top:4px;font-family:-apple-system,'Liberation Sans',sans-serif">Guten Abend</div>
</div>
<div class="glass field" style="position:absolute;left:${g}px;width:${W}px;top:178px;height:50px;border-color:var(--accent)"><span style="color:var(--accent);font-weight:700;font-size:18px">›</span><span class="ph">suchen, fragen, erstellen</span><span class="kbd" style="margin-right:6px">/</span></div>
${stepsHero(mode, g, 236, W, 196, 140).replace('class="tile glass"', 'class="tile glass focus"')}
${newSlot(g, 440, W, 84).replace('border:1.5px dashed var(--label3)', 'border:1.5px dashed rgba(255,255,255,.22);border-radius:12px')}
${setupC.map(([n, sub, st], i) => {
    const pw = (W - 2 * g) / 3;
    return `<div class="tile glass" style="left:${g + i * (pw + g)}px;top:532px;width:${pw}px;height:112px;padding:12px">
  <div class="mono" style="font-size:12px;font-weight:600">0${i + 2} ${n}</div>
  <div class="mono" style="font-size:11px;color:var(--label2);margin-top:8px;line-height:1.35">${sub}</div>
  <div class="mono" style="position:absolute;left:12px;bottom:11px;font-size:11px;color:${st === 'aus' ? 'var(--label3)' : T(mode).green}">● ${st}</div></div>`;
  }).join('')}
<div class="glass" style="position:absolute;left:${g}px;width:${W}px;top:652px;height:78px;padding:12px 14px">
  <div class="mono" style="display:flex;justify-content:space-between;font-size:12px;color:var(--label2)"><b style="color:var(--label)">thema</b><span>${wp ? 'hintergrund: ' + wp.key : 'horizont-palette'}</span></div>
  <div style="display:flex;gap:10px;margin-top:12px">${[['dämmerung', '#6B3F78', '#D98A78'], ['tiefsee', '#0F3B4F', '#5CCBF5'], ['wald', '#1F3A2A', '#9ECE6A']].map(([n, a, b], i) => `<span class="mono" style="display:inline-flex;align-items:center;gap:6px;font-size:12px;color:${i ? 'var(--label2)' : 'var(--label)'}"><i style="width:14px;height:14px;border-radius:4px;background:linear-gradient(180deg,${a},${b});border:1.5px solid ${i ? 'rgba(255,255,255,.18)' : 'var(--accent)'}"></i>${n}</span>`).join('')}</div>
</div>
<div class="mono" style="position:absolute;left:0;right:0;top:800px;text-align:center;font-size:11px;color:var(--label3)">v0.1.0 (1)</div>
<div class="homebar"></div></div>`;
  return page(`home-outer-bc-${wp ? wp.key : 'dark'}`, w, h, mode, body, bcCss, true);
}

function homeInnerBC(wp) {
  const p = inner('dark', { bc: true, wp });
  return p;
}

function compare(name, title, sub, items, fw, fh, s, cols) {
  const gap = 40, pad = 60;
  const cw = fw * s;
  const w = pad * 2 + cols * cw + (cols - 1) * gap;
  const rows = Math.ceil(items.length / cols), rowH = fh * s + 120;
  const h = 130 + rows * rowH - 10;
  const frame = (i, [file, label, text]) => {
    const x = pad + (i % cols) * (cw + gap), y = 120 + Math.floor(i / cols) * rowH;
    return `<div style="position:absolute;left:${x}px;top:${y}px;width:${cw}px;height:${fh * s}px;border-radius:${fw > 800 ? 18 : 40 * s}px;overflow:hidden;box-shadow:0 20px 50px rgba(0,0,0,.45)">
<iframe src="${file}.html" width="${fw}" height="${fh}" style="border:0;transform:scale(${s});transform-origin:0 0"></iframe></div>
<div style="position:absolute;left:${x}px;width:${cw}px;top:${y + fh * s + 18}px"><div style="font-size:18px;font-weight:700">${label}</div><div style="font-size:13.5px;color:var(--label2);margin-top:4px;line-height:1.45">${text}</div></div>`;
  };
  const body = `<div style="position:absolute;inset:0;background:#0d0e16"></div>
<div style="position:absolute;left:${pad}px;top:36px"><div style="font-size:24px;font-weight:800">${title}</div><div style="font-size:15px;color:var(--label2);margin-top:4px">${sub}</div></div>
${items.map((it, i) => frame(i, it)).join('')}`;
  return page(name, Math.round(w), Math.round(h), 'dark', body, '', false);
}

// ── Richtung D: schlicht, Struktur statt Effekte ──
const dPal = {
  dark: { bg: '#0A0A0B', surface: '#121214', raised: '#18181B', border: '#242428', fg: '#EDEDEF', fg2: '#8E8E95', fg3: '#5C5C63' },
  light: { bg: '#FAFAFA', surface: '#FFFFFF', raised: '#F3F3F4', border: '#E5E5E8', fg: '#111113', fg2: '#6B6B72', fg3: '#A3A3A9' },
};
const dAccent = { dark: '#FF6A1F', light: '#E5530A' };

function dCss(v, mode) {
  const p = dPal[mode];
  const acc = v === 'd2' ? dAccent[mode] : p.fg;
  return `:root{--accent:${acc};--on-accent:${mode === 'dark' && v === 'd1' ? p.bg : '#fff'}}
body.${mode}{--label:${p.fg};--label2:${p.fg2};--label3:${p.fg3};--edge:${p.border};background:${p.bg};letter-spacing:-.011em}
.d-bg{position:absolute;inset:0;background:${p.bg}}
.d-line{height:1px;background:${p.border}}
.d-sec{font-size:13px;font-weight:600;color:${p.fg2}}
.d2 .d-sec{font-family:${mono};font-size:11px;font-weight:500;letter-spacing:.08em;text-transform:uppercase;color:${p.fg3}}
.d-group{position:absolute}
.d2 .d-group{background:${p.surface};border:1px solid ${p.border};border-radius:14px;overflow:hidden}
.d-row{display:flex;align-items:center;gap:14px;padding:0 16px;height:58px}
.d-row+.d-row{border-top:1px solid ${p.border}}
.d1 .d-row{padding:0 4px}
.d-icon{width:36px;height:36px;border-radius:10px;display:flex;align-items:center;justify-content:center;flex:none;background:${p.raised};border:1px solid ${p.border};color:${p.fg}}
.d-app{background:${mode === 'dark' ? p.fg : p.fg};color:${p.bg};border:none}
.d2 .d-app{background:${p.raised};color:var(--accent);border:1px solid ${p.border}}
.d-name{font-size:16px;font-weight:600}
.d-sub{font-size:13px;color:${p.fg2};margin-top:1px}
.d-status{font-size:13px;color:${p.fg2};display:flex;align-items:center;gap:7px}
.d-dot{width:7px;height:7px;border-radius:50%;background:var(--accent)}
.d-dot.off{background:transparent;box-shadow:inset 0 0 0 1.5px ${p.fg3}}
.d-kbd{display:inline-flex;align-items:center;height:22px;padding:0 7px;border:1px solid ${p.border};border-radius:6px;font-family:${mono};font-size:11.5px;color:${p.fg2}}
.d1 .d-kbd{display:none}
.d-n{display:none}.d2 .d-n{display:inline;color:var(--accent);margin-right:6px}
.d-field{display:flex;align-items:center;gap:10px;background:${p.surface};border:1px solid ${p.border};border-radius:14px;padding:0 14px;font-size:16px;color:${p.fg2}}
.d-btn{display:flex;align-items:center;justify-content:center;background:${p.surface};border:1px solid ${p.border};border-radius:14px;color:${p.fg}}
.d-micro{font-family:${mono};font-size:11px;letter-spacing:.06em;color:${p.fg3}}
.d1 .d-micro{display:none}
.d1-only{display:none}.d1 .d1-only{display:block}
.d-panel{background:${p.surface}!important;border:1px solid ${p.border}!important;border-radius:14px;overflow:hidden}
.d-track{height:3px;border-radius:2px;background:${p.border};overflow:hidden}.d-track i{display:block;height:100%;background:var(--accent)}`;
}

const dSetup = [['widget', 'Widgets', 'Schritte, Mini-App', 'Bereit', true], ['watch', 'Watch', 'Schritte als Komplikation', 'Verbunden', true], ['keyboard', 'Tastatur', 'In Einstellungen aktivieren', 'Aus', false]];

function dSystemBar(trail, w, { top = 54, left = 20, right = 20 } = {}) {
  return `<div style="position:absolute;left:${left}px;right:${right}px;top:${top}px;height:40px;display:flex;align-items:center;gap:8px;font-size:14px">
  <span style="display:flex">${logo(16)}</span><span style="font-weight:600">Orbit</span><span style="color:var(--label3)">/</span><span style="color:var(--label2)">${trail}</span>
  <span style="flex:1"></span>
  <span style="display:flex;align-items:center;gap:5px;color:var(--label2)">${icon('watch', 16)}<i class="d-dot"></i></span>
  <span style="color:var(--label2);display:flex;margin-left:10px">${icon('gear', 17)}</span>
</div>
<div class="d-line" style="position:absolute;left:0;width:${w}px;top:${top + 40}px"></div>`;
}

function dDock(w, placeholder, bottom = 30) {
  return `<div style="position:absolute;left:16px;right:16px;bottom:${bottom}px;display:flex;gap:8px">
  <span class="d-btn" style="width:52px;height:52px">${icon('home', 21)}</span>
  <div class="d-field" style="flex:1;height:52px">${icon('search', 18)}<span style="flex:1">${placeholder}</span><span class="d-kbd">/</span></div>
</div>`;
}

function dStepsCard(v, x, y, wd, ht, big = 44, panel = false) {
  return `<div class="d-group${panel ? ' d-panel' : ''}" style="left:${x}px;top:${y}px;width:${wd}px;height:${ht}px;${v === 'd1' && !panel ? '' : 'padding:' + (panel ? 18 : 16) + 'px'}">
  <div style="display:flex;align-items:center;gap:12px"><span class="d-icon d-app">${icon('walk', 20, 2)}</span>
    <div style="flex:1"><div class="d-name">Schritte</div><div class="d-micro" style="margin-top:2px">HEALTH · STAND 20:38</div><div class="d-sub d1-only">Stand 20:38</div></div>
    <span style="color:var(--label3)">${icon('chevron', 18)}</span></div>
  <div style="display:flex;align-items:baseline;gap:8px;margin-top:${ht > 170 ? 30 : 18}px"><span class="num" style="font-size:${big}px;font-weight:600;letter-spacing:-.035em">6.843</span><span style="font-size:15px;color:var(--label2)">/ 10.000</span><span style="flex:1"></span><span style="font-size:15px;color:var(--label2)">68 %</span></div>
  <div class="d-track" style="margin-top:12px"><i style="width:68.4%"></i></div>
</div>`;
}

function dNewRow(v, x, y, wd) {
  return `<div class="d-group" style="left:${x}px;top:${y}px;width:${wd}px"><div class="d-row">
  <span class="d-icon" style="border-style:dashed;background:transparent">${icon('plus', 18, 1.8)}</span>
  <div style="flex:1"><div class="d-name">Neue Mini-App</div><div class="d-sub">Im Launcher beschreiben</div></div><span class="d-kbd">/neu</span></div></div>`;
}

function dSetupGroup(x, y, wd) {
  return `<div class="d-group" style="left:${x}px;top:${y}px;width:${wd}px">${dSetup.map(([ic, n, sub, st, on]) => `<div class="d-row">
  <span class="d-icon">${icon(ic, 18)}</span><div style="flex:1;min-width:0"><div class="d-name">${n}</div><div class="d-sub">${sub}</div></div>
  <span class="d-status"><i class="d-dot${on ? '' : ' off'}"></i>${st}</span></div>`).join('')}</div>`;
}

function homeOuterD(v, mode) {
  const w = 402, h = 874, x = v === 'd1' ? 20 : 16, W = w - 2 * x;
  const body = `<div class="${v}" style="position:absolute;inset:0"><div class="d-bg"></div>
${statusBar()}
${dSystemBar('Übersicht', w)}
<div style="position:absolute;left:20px;top:116px">
  <div style="font-size:30px;font-weight:600;letter-spacing:-.025em">Guten Abend</div>
  <div style="font-size:15px;color:var(--label2);margin-top:4px">Samstag, 12. Dezember · noch 3.157 Schritte</div>
</div>
<div class="d-sec" style="position:absolute;left:20px;top:200px"><span class="d-n">01</span>Mini-Apps</div>
${dStepsCard(v, x, 226, W, v === 'd1' ? 132 : 162)}
${v === 'd1' ? `<div class="d-line" style="position:absolute;left:20px;right:20px;top:372px"></div>` : ''}
${dNewRow(v, x, v === 'd1' ? 380 : 400, W)}
<div class="d-sec" style="position:absolute;left:20px;top:${v === 'd1' ? 470 : 486}px"><span class="d-n">02</span>System</div>
${dSetupGroup(x, v === 'd1' ? 496 : 512, W)}
<div style="position:absolute;left:20px;top:${v === 'd1' ? 690 : 710}px;font-size:12px;color:var(--label3)">Orbit 0.1.0 (1)</div>
${dDock(w, 'Öffnen, fragen, erstellen')}
<div class="homebar"></div></div>`;
  return page(`home-outer-${v}-${mode}`, w, h, mode, body, dCss(v, mode), false);
}

function homeInnerD(v, mode) {
  const w = 1000, h = 704, side = 236, right = w - 64;
  const mx = side + 32, mw = right - 32 - mx;
  const nav = (ic, label, { sel, trail = '', app } = {}) => `<div style="display:flex;align-items:center;gap:10px;height:36px;padding:0 10px;border-radius:9px;font-size:14.5px;position:relative;${sel ? 'background:var(--sel);font-weight:600' : 'color:var(--label)'}">${sel && v === 'd2' ? '<i style="position:absolute;left:-12px;top:9px;width:2px;height:18px;border-radius:1px;background:var(--accent)"></i>' : ''}<span style="display:flex;color:${app ? 'var(--accent)' : 'var(--label2)'}">${icon(ic, 17, app ? 2 : 1.8)}</span><span style="flex:1">${label}</span>${trail}</div>`;
  const pw = (mw - 24) / 3;
  const body = `<div class="${v}" style="position:absolute;inset:0;--sel:${dPal[mode].raised}"><div class="d-bg"></div>
${sideStatus()}
<div style="position:absolute;left:0;top:0;bottom:0;width:${side}px;border-right:1px solid var(--edge);background:${v === 'd2' ? dPal[mode].surface : 'transparent'};padding:18px 12px;display:flex;flex-direction:column;gap:2px">
  <div style="display:flex;align-items:center;gap:8px;font-size:15px;font-weight:600;padding:0 10px 18px">${logo(17)}Orbit</div>
  ${nav('home', 'Übersicht', { sel: true })}
  <div class="d-sec" style="padding:18px 10px 6px">Mini-Apps</div>
  ${nav('walk', 'Schritte', { app: true, trail: '<span class="num" style="font-size:12.5px;color:var(--label2)">6.843</span>' })}
  ${nav('plus', 'Neue Mini-App')}
  <div class="d-sec" style="padding:18px 10px 6px">System</div>
  ${nav('widget', 'Widgets')}
  ${nav('watch', 'Watch', { trail: '<i class="d-dot"></i>' })}
  ${nav('keyboard', 'Tastatur', { trail: '<i class="d-dot off"></i>' })}
  <div style="flex:1"></div>
  <div style="font-size:12px;color:var(--label3);padding:0 10px">Orbit 0.1.0 (1)</div>
</div>
<div style="position:absolute;left:${side + 24}px;right:${w - right + 16}px;top:12px;height:40px;display:flex;align-items:center;gap:8px;font-size:14px">
  <span style="color:var(--label2)">Übersicht</span><span style="flex:1"></span>
  <div class="d-field" style="width:340px;height:36px;font-size:14px;border-radius:10px">${icon('search', 16)}<span style="flex:1">Öffnen, fragen, erstellen</span><span class="d-kbd">/</span></div>
  <span style="flex:1"></span><span style="color:var(--label2)">Sa, 12. Dezember</span>
</div>
<div class="d-line" style="position:absolute;left:${side}px;width:${right - side}px;top:64px"></div>
<div style="position:absolute;left:${mx}px;top:96px">
  <div style="font-size:32px;font-weight:600;letter-spacing:-.025em">Guten Abend</div>
  <div style="font-size:15px;color:var(--label2);margin-top:4px">Noch 3.157 Schritte bis zum Tagesziel.</div>
</div>
<div class="d-sec" style="position:absolute;left:${mx}px;top:184px"><span class="d-n">01</span>Mini-Apps</div>
${dStepsCard(v, mx, 210, mw - 236, 186, 56, true)}
<div class="d-group" style="left:${right - 32 - 224}px;top:210px;width:224px;height:186px;border:1px dashed var(--edge);border-radius:14px;display:flex;flex-direction:column;align-items:center;justify-content:center;gap:8px;text-align:center;background:transparent">
  <span class="d-icon" style="background:transparent;border-style:dashed">${icon('plus', 18)}</span><div class="d-name">Neue Mini-App</div><div class="d-sub">Im Launcher beschreiben</div><span class="d-kbd">/neu</span></div>
<div class="d-sec" style="position:absolute;left:${mx}px;top:428px"><span class="d-n">02</span>System</div>
${dSetup.map(([ic, n, sub, st, on], i) => `<div class="d-group" style="left:${mx + i * (pw + 12)}px;top:454px;width:${pw}px;height:118px;padding:16px;background:${dPal[mode].surface};border:1px solid var(--edge);border-radius:14px">
  <span class="d-icon" style="width:32px;height:32px">${icon(ic, 17)}</span>
  <div class="d-name" style="margin-top:12px">${n}</div>
  <div class="d-sub">${sub}</div><span class="d-status" style="position:absolute;top:18px;right:16px"><i class="d-dot${on ? '' : ' off'}"></i>${st}</span></div>`).join('')}
</div>`;
  return page(`home-inner-${v}-${mode}`, w, h, mode, body, dCss(v, mode), false);
}

function stepsD(v, mode) {
  const w = 402, h = 874, p = dPal[mode];
  const acc = v === 'd2' ? dAccent[mode] : p.fg;
  const body = `<div class="${v}" style="position:absolute;inset:0"><div class="d-bg"></div>
${statusBar()}
${dSystemBar('Schritte', w)}
<div style="position:absolute;left:12px;right:16px;top:102px;height:40px;display:flex;align-items:center;gap:4px;font-size:15px;color:var(--label2)">
  ${icon('back', 20, 2)}<span>Übersicht</span><span style="flex:1"></span>
  <span class="d-btn" style="width:36px;height:36px;border-radius:10px">${icon('widget', 17)}</span>
  <span class="d-btn" style="width:36px;height:36px;border-radius:10px;margin-left:6px">${icon('more', 18)}</span>
</div>
<div style="position:absolute;left:20px;right:20px;top:152px;display:flex;align-items:center;gap:14px">
  <span class="d-icon d-app" style="width:48px;height:48px;border-radius:13px">${icon('walk', 26, 2)}</span>
  <div><div style="font-size:26px;font-weight:600;letter-spacing:-.02em">Schritte</div><div style="font-size:13px;color:var(--label2);margin-top:2px">Deine Schritte heute und dein Tagesziel.</div></div>
</div>
<div class="d-line" style="position:absolute;left:20px;right:20px;top:222px"></div>
<div style="position:absolute;left:24px;right:24px;top:246px;display:flex;flex-direction:column;align-items:center;gap:26px">
  <div style="font-size:15px;font-weight:500;color:var(--label2)">Heute, Samstag</div>
  <div style="position:relative;width:228px;height:228px">
    <svg width="228" height="228" viewBox="0 0 228 228" style="transform:rotate(-90deg)"><circle cx="114" cy="114" r="106" fill="none" stroke="${p.border}" stroke-width="8"/><circle cx="114" cy="114" r="106" fill="none" stroke="${acc}" stroke-width="8" stroke-linecap="round" stroke-dasharray="${2 * Math.PI * 106 * 0.684} 999"/></svg>
    <div style="position:absolute;inset:0;display:flex;flex-direction:column;align-items:center;justify-content:center;gap:2px">
      <span style="color:var(--label2)">${icon('walk', 22, 2)}</span>
      <span class="num" style="font-size:46px;font-weight:600;letter-spacing:-.035em">6.843</span>
      <span style="font-size:14px;color:var(--label2)">von 10.000</span></div></div>
  <div style="align-self:stretch;display:flex;flex-direction:column;gap:10px">
    <div style="display:flex;justify-content:space-between;align-items:baseline"><span style="font-size:16px;font-weight:600">68 % vom Tagesziel</span><span style="font-size:13px;color:var(--label2)">Stand 20:38</span></div>
    <div class="d-track"><i style="width:68.4%"></i></div>
  </div>
</div>
<div class="d-group" style="left:16px;right:16px;top:650px;${v === 'd1' ? 'border-top:1px solid var(--edge);border-bottom:1px solid var(--edge)' : ''}"><div class="d-row">
  <span class="d-icon">${icon('widget', 18)}</span><div style="flex:1"><div class="d-name">Als Widget und auf der Watch</div><div class="d-sub">Klein, Mittel, Sperrbildschirm, Komplikation</div></div><span style="color:var(--label3)">${icon('chevron', 18)}</span></div></div>
${dDock(w, 'Schritte ändern …')}
<div class="homebar"></div></div>`;
  return page(`miniapp-steps-${v}-${mode}`, w, h, mode, body, dCss(v, mode), false);
}

// ── E · Bergsee: Landschaft im Vordergrund, UI schwebt leicht darüber ──
const eCss = (night) => `
.e{--fg:${night ? '#F3F1FF' : '#1D1934'};--fg2:${night ? 'rgba(238,236,255,.72)' : 'rgba(29,25,52,.62)'};--fg3:${night ? 'rgba(238,236,255,.46)' : 'rgba(29,25,52,.42)'};
--panel:${night ? 'rgba(20,24,56,.52)' : 'rgba(255,255,255,.62)'};--panel2:${night ? 'rgba(30,34,72,.68)' : 'rgba(255,255,255,.82)'};
--line:${night ? 'rgba(255,255,255,.14)' : 'rgba(255,255,255,.75)'};--shadow:${night ? '0 12px 32px rgba(0,0,20,.35)' : '0 12px 32px rgba(70,50,120,.16)'};
--sel:${night ? 'rgba(255,255,255,.14)' : 'rgba(255,255,255,.92)'};--acc:${night ? '#B9A6FF' : '#6A4DF0'};--ok:${night ? '#5BE39A' : '#1FA463'};color:var(--fg)}
.e .fr{background:var(--panel);-webkit-backdrop-filter:blur(24px) saturate(160%);backdrop-filter:blur(24px) saturate(160%);border:1px solid var(--line);box-shadow:var(--shadow)}
.e .fr2{background:var(--panel2);-webkit-backdrop-filter:blur(24px) saturate(160%);backdrop-filter:blur(24px) saturate(160%);border:1px solid var(--line);box-shadow:var(--shadow)}
.e .ek{display:inline-flex;align-items:center;height:22px;padding:0 7px;border-radius:6px;font-family:${mono};font-size:11.5px;color:var(--fg2);background:${night ? 'rgba(255,255,255,.08)' : 'rgba(29,25,52,.06)'}}
.e .nav{display:flex;align-items:center;gap:10px;height:36px;padding:0 10px;border-radius:10px;font-size:14.5px;color:var(--fg)}
.e .nav.sel{background:var(--sel);font-weight:600;box-shadow:${night ? 'none' : '0 1px 3px rgba(70,50,120,.12)'}}
.e .nav .ic{color:var(--fg2)}
.e .esec{font-size:12px;font-weight:600;color:var(--fg3);padding:16px 10px 6px;display:flex;justify-content:space-between;align-items:center}
.e .app{width:52px;height:52px;border-radius:14px;display:flex;align-items:center;justify-content:center;flex:none}
.e .dot{width:7px;height:7px;border-radius:50%;background:var(--ok);display:inline-block}
.e .dot.off{background:transparent;box-shadow:inset 0 0 0 1.5px var(--fg3)}
.e .clock{font-family:"SF Pro Display","Inter","Liberation Sans",sans-serif;font-weight:700;letter-spacing:-.05em;line-height:1;font-variant-numeric:tabular-nums;color:var(--fg)}
`;

// ── E: weitere Bildschirme (Mini-App-Fenster, Launcher, Einrichtung, Widgets, Sperrbildschirm, Watch) ──
const eCss2 = (night) => `
.e .win{background:${night ? 'rgba(16,20,48,.74)' : 'rgba(255,255,255,.78)'};-webkit-backdrop-filter:blur(30px) saturate(160%);backdrop-filter:blur(30px) saturate(160%);border:1px solid var(--line);box-shadow:var(--shadow);border-radius:30px;overflow:hidden;display:flex;flex-direction:column}
.e .card{background:${night ? 'rgba(255,255,255,.07)' : 'rgba(255,255,255,.72)'};border:1px solid ${night ? 'rgba(255,255,255,.08)' : 'rgba(255,255,255,.9)'};border-radius:16px}
.e .row{display:flex;align-items:center;gap:12px;padding:12px 14px}
.e .row+.row{border-top:1px solid ${night ? 'rgba(255,255,255,.08)' : 'rgba(29,25,52,.07)'}}
.e .eh{font-size:13px;font-weight:600;color:var(--fg2);padding:16px 6px 7px}
.e .foot{font-size:12.5px;color:var(--fg2);padding:7px 6px 0;line-height:1.4}
.e .num-c{width:22px;height:22px;border-radius:50%;flex:none;display:flex;align-items:center;justify-content:center;font-size:12px;font-weight:700;color:var(--acc);background:${night ? 'rgba(185,166,255,.16)' : 'rgba(106,77,240,.1)'}}
.e .step{display:flex;gap:11px;align-items:flex-start;font-size:14px;line-height:1.4;padding:9px 14px}
.e .rb{width:38px;height:38px;border-radius:50%;display:flex;align-items:center;justify-content:center;background:${night ? 'rgba(255,255,255,.1)' : 'rgba(255,255,255,.85)'};border:1px solid var(--line);color:var(--fg)}
.e .pill{display:inline-flex;align-items:center;gap:6px;height:28px;padding:0 11px;border-radius:14px;font-size:12.5px;font-weight:600;background:${night ? 'rgba(255,255,255,.08)' : 'rgba(29,25,52,.05)'}}
.e .btn{display:inline-flex;align-items:center;justify-content:center;gap:8px;height:44px;border-radius:14px;font-size:15px;font-weight:600}
.e .btn.pri{background:var(--acc);color:${night ? '#16122E' : '#fff'}}
.e .btn.sek{background:${night ? 'rgba(255,255,255,.1)' : 'rgba(255,255,255,.9)'};border:1px solid var(--line);color:var(--fg)}
.e .warn{background:#F08A3C}
.e .key{height:42px;border-radius:9px;display:flex;align-items:center;justify-content:center;font-size:19px;background:${night ? 'rgba(255,255,255,.14)' : 'rgba(255,255,255,.88)'};box-shadow:0 1px 0 ${night ? 'rgba(0,0,0,.4)' : 'rgba(60,40,100,.18)'};color:var(--fg)}
.e .key.f{background:${night ? 'rgba(255,255,255,.07)' : 'rgba(205,198,226,.85)'};font-size:15px}
`;
// Runde 7 „Orbit OS“: Orbit fühlt sich wie der Home-Bildschirm eines eigenen Betriebssystems an.
// Die Eingabe ist der Haupteingang, Einstellungen und Zustand liegen hinter dem Systemknopf (Schublade),
// Mini-Apps öffnen sich als eigenständige App-Fenster. Alle UI-Texte sind Englisch.
const eCss3 = (night) => `
.e{--sep:${night ? 'rgba(255,255,255,.1)' : 'rgba(29,25,52,.08)'}}
.e .appwin{background:${night ? 'rgba(14,18,44,.9)' : 'rgba(250,248,253,.93)'};-webkit-backdrop-filter:blur(40px) saturate(150%);backdrop-filter:blur(40px) saturate(150%);border:1px solid ${night ? 'rgba(255,255,255,.12)' : 'rgba(255,255,255,.95)'};box-shadow:0 24px 60px ${night ? 'rgba(0,0,16,.55)' : 'rgba(50,30,100,.26)'};overflow:hidden;display:flex;flex-direction:column}
.e .prompt{box-shadow:0 0 0 5px ${night ? 'rgba(185,166,255,.13)' : 'rgba(106,77,240,.09)'},var(--shadow)}
.e .chip{display:inline-flex;align-items:center;gap:6px;height:32px;padding:0 12px;border-radius:16px;font-size:13.5px;font-weight:500;color:var(--fg);background:var(--panel);-webkit-backdrop-filter:blur(24px) saturate(160%);backdrop-filter:blur(24px) saturate(160%);border:1px solid var(--line);white-space:nowrap}
.e .chip .ic{color:var(--acc)}
.e .cb{width:40px;height:40px;border-radius:50%;display:flex;align-items:center;justify-content:center;flex:none;color:var(--fg2)}
.e .cb.send{background:var(--acc);color:${night ? '#16122E' : '#fff'}}
.e .caret2{display:inline-block;width:2px;height:20px;background:var(--acc);vertical-align:-4px;margin-left:2px;border-radius:1px}
.e .lbl{font-size:12.5px;font-weight:500;text-align:center;margin-top:7px;color:var(--fg);white-space:nowrap}
.e .kind{font-size:11px;font-weight:700;letter-spacing:.07em;text-transform:uppercase;color:var(--fg3);padding:14px 6px 7px}
.e .tog{width:46px;height:28px;border-radius:14px;position:relative;flex:none;background:${night ? 'rgba(255,255,255,.16)' : 'rgba(29,25,52,.12)'}}
.e .tog i{position:absolute;left:2px;top:2px;width:24px;height:24px;border-radius:50%;background:#fff;box-shadow:0 1px 3px rgba(0,0,0,.25)}
.e .bub{max-width:80%;padding:10px 14px;border-radius:18px 18px 6px 18px;background:var(--acc);color:${night ? '#16122E' : '#fff'};font-size:15px;line-height:1.35}
.e .chk{width:20px;height:20px;border-radius:50%;flex:none;display:flex;align-items:center;justify-content:center}
.e .ibox{width:30px;height:30px;border-radius:8px;flex:none;display:flex;align-items:center;justify-content:center;color:#fff}
`;
const ePage = (name, night, w, h, body) => page(name, w, h, night ? 'dark' : 'light', body, eCss(night) + eCss2(night) + eCss3(night), false);
const N = (night) => (night ? 'nacht' : 'hell');
const eWall = (night, w = 402, h = 874) => bergsee(w, h, { night, hy: h * 0.6, sunX: 0.74, sunH: 0.26, ampScale: 0.55 });
const eWallIn = (night) => bergsee(1000, 704, { night, hy: 704 * 0.62, sunX: 0.8, sunH: 0.64 });
const eVeil = (night) => `<div style="position:absolute;inset:0;background:${night ? 'rgba(8,10,28,.45)' : 'rgba(245,240,250,.4)'};-webkit-backdrop-filter:blur(22px);backdrop-filter:blur(22px)"></div>`;
const homebar = '<div class="homebar" style="background:var(--fg)"></div>';
const sepV = (night, hgt = 34) => `<i style="width:1px;height:${hgt}px;background:${night ? 'rgba(255,255,255,.16)' : 'rgba(29,25,52,.12)'}"></i>`;
const eStatus = (text, kind) => `<span class="pill" style="color:${kind === 'ok' ? 'var(--ok)' : kind === 'warn' ? '#E07A2C' : 'var(--fg2)'}"><i class="dot${kind === 'off' ? ' off' : ''}" style="${kind === 'warn' ? 'background:#F08A3C' : ''}"></i>${text}</span>`;
const rTile = (s, bg, ic, sw = 1.9, k = 0.46) => `<span class="app" style="width:${s}px;height:${s}px;border-radius:${Math.round(s * 0.27)}px;background:${bg};color:#fff">${icon(ic, Math.round(s * k), sw)}</span>`;
const sysTile = (ic, s = 46) => rTile(s, 'linear-gradient(160deg,#5D5888,#35315C)', ic);
const stepsTile = (s = 46) => rTile(s, 'linear-gradient(160deg,#6BE59B,#1FAE6A)', 'walk', 2.1, 0.54);
const sleepTile = (s = 46) => rTile(s, 'linear-gradient(160deg,#9C98FF,#4B44C9)', 'moon', 2, 0.5);
const appsTile = (s = 52) => rTile(s, 'linear-gradient(160deg,#4A4670,#2B2848)', 'grid');
const newTile = (night, s = 52) => `<span class="app" style="width:${s}px;height:${s}px;border-radius:${Math.round(s * 0.27)}px;background:${night ? 'rgba(255,255,255,.1)' : 'rgba(255,255,255,.9)'};color:var(--acc);border:1.5px dashed ${night ? 'rgba(255,255,255,.3)' : 'rgba(106,77,240,.35)'}">${icon('plus', Math.round(s * 0.46), 2)}</span>`;
const addTile = (night, s = 52) => `<span class="app" style="width:${s}px;height:${s}px;border-radius:${Math.round(s * 0.27)}px;background:transparent;color:var(--fg2);border:1.5px dashed ${night ? 'rgba(255,255,255,.3)' : 'rgba(29,25,52,.25)'}">${icon('link', Math.round(s * 0.42), 1.9)}</span>`;
const eSteps = (items) => `<div class="card">${items.map((t, i) => `<div class="step"><span class="num-c">${i + 1}</span><span>${t}</span></div>`).join('')}</div>`;

// Systemknopf: das Orbit-Zeichen öffnet die Seitenleiste als Schublade (Einstellungen, Zustand, Logs).
const eSysBtn = (x = 18, y = 58) => `<span class="fr" style="position:absolute;left:${x}px;top:${y}px;width:44px;height:44px;border-radius:50%;display:flex;align-items:center;justify-content:center;box-shadow:none">${logo(22)}</span>`;

const PH = 'Ask, tell, or build anything';
function ePrompt({ left, right, width, top, bottom, h = 58, text = '', ph = PH, focused = false, fs = 17 }) {
  const pos = [left != null && `left:${left}px`, right != null && `right:${right}px`, width != null && `width:${width}px`, top != null && `top:${top}px`, bottom != null && `bottom:${bottom}px`].filter(Boolean).join(';');
  const val = text
    ? `<span style="flex:1;min-width:0;white-space:nowrap;overflow:hidden">${text}<i class="caret2"></i></span>`
    : `<span style="flex:1;min-width:0;color:var(--fg2);white-space:nowrap;overflow:hidden;text-overflow:ellipsis">${ph}</span>`;
  return `<div class="fr2 prompt" style="position:absolute;${pos};height:${h}px;border-radius:${Math.round(h * 0.34)}px;display:flex;align-items:center;gap:11px;padding:0 9px 0 17px;font-size:${fs}px;${focused ? 'border:1.5px solid var(--acc);' : ''}"><span style="color:var(--acc);display:flex">${icon('sparkle', 21)}</span>${val}${text ? `<span class="cb send">${icon('up', 19, 2.4)}</span>` : `<span class="cb">${icon('mic', 20)}</span>`}</div>`;
}
const SUGG = [['sparkle', 'New mini-app'], ['moon', 'How did I sleep?'], ['walk', 'Steps today']];
const eChips = (style, items = SUGG) => `<div style="position:absolute;${style};display:flex;flex-wrap:wrap;gap:8px;justify-content:center">${items.map(([ic, t]) => `<span class="chip">${icon(ic, 15, 2)}${t}</span>`).join('')}</div>`;
// Dock: Launcher, dann vom Nutzer Angeheftetes (Mini-Apps, Kurzbefehle, Links). Nichts ist vorbelegt.
const eDock = (night) => `<div class="fr" style="display:flex;align-items:center;gap:12px;padding:10px 12px;border-radius:24px">${appsTile()}${sepV(night)}${stepsTile(52)}</div>`;

// Seitenleiste: innen immer sichtbar, außen als Schublade hinter dem Systemknopf.
const eStat = [['sync', 'Executor', 'Synced 20:38'], ['sparkle', 'AI provider', 'Connected'], ['heart', 'Data access', '5 of 7'], ['watch', 'Watch', 'Connected']];
function eSideContent(night, { sel = 'home', close = false } = {}) {
  const nav = (ic, label, { on, trail = '', app, acc } = {}) => `<div class="nav${on ? ' sel' : ''}">${app || `<span class="ic" style="display:flex${acc ? ';color:var(--acc)' : ''}">${icon(ic, 18)}</span>`}<span style="flex:1${acc ? ';color:var(--acc)' : ''}">${label}</span>${trail}</div>`;
  const mini = `<span style="width:22px;height:22px;border-radius:6px;background:linear-gradient(160deg,#6BE59B,#1FAE6A);color:#fff;display:flex;align-items:center;justify-content:center">${icon('walk', 14, 2.2)}</span>`;
  return `<div style="display:flex;align-items:center;gap:9px;padding:2px 6px 12px;font-size:17px;font-weight:700">${logo(22)}Orbit<span style="flex:1"></span><span style="color:var(--fg2);display:flex">${icon(close ? 'close' : 'sidebar', 18)}</span></div>
  ${nav('home', 'Home', { on: sel === 'home' })}
  ${nav('grid', 'Apps', { on: sel === 'apps' })}
  <div class="esec">Mini-apps<span style="display:flex;align-items:center;gap:4px;font-weight:500">${icon('sync', 13, 2)}synced</span></div>
  ${nav('walk', 'Steps', { on: sel === 'steps', app: mini, trail: '<span class="num" style="font-size:12.5px;color:var(--fg2)">6,843</span>' })}
  ${nav('plus', 'New mini-app', { acc: true })}
  <div class="esec">Shortcuts</div>
  <div class="nav" style="color:var(--fg3);border:1px dashed ${night ? 'rgba(255,255,255,.2)' : 'rgba(29,25,52,.18)'};font-size:13.5px">${icon('link', 16)}<span>Add a shortcut or link</span></div>
  <div class="esec">Status</div>
  <div class="card" style="padding:4px 0">${eStat.map(([ic, n, s]) => `<div style="display:flex;align-items:center;gap:10px;padding:7px 10px;font-size:13.5px"><span style="color:var(--fg2);display:flex">${icon(ic, 16)}</span><span style="flex:1">${n}</span><span style="font-size:12px;color:var(--fg2);display:flex;align-items:center;gap:6px"><i class="dot"></i>${s}</span></div>`).join('')}</div>
  <div style="flex:1"></div>
  ${nav('logs', 'Logs', { on: sel === 'logs' })}
  ${nav('gear', 'Settings', { on: sel === 'settings', trail: '<span style="font-size:11.5px;color:var(--fg3)">0.1.0 (1)</span>' })}`;
}
const eSidebar = (night, sel) => `<div class="fr" style="position:absolute;left:0;top:0;bottom:0;width:252px;border-radius:0;border-width:0 1px 0 0;box-shadow:none;padding:16px 12px;display:flex;flex-direction:column;gap:2px">${eSideContent(night, { sel })}</div>`;

// Rechte Systemspalte des iPhone Duo: Statusanzeigen von iOS, darunter nur Zurück und „+“ (neue Mini-App).
function duoColumn({ back = false } = {}) {
  const b = (ic, on = true) => `<span class="fr" style="width:44px;height:44px;border-radius:50%;display:flex;align-items:center;justify-content:center;box-shadow:none;${on ? '' : 'opacity:.38'}">${icon(ic, 20, 2.2)}</span>`;
  return `<div style="position:absolute;right:0;top:0;bottom:0;width:64px;display:flex;flex-direction:column;align-items:center;padding:22px 0 18px;gap:12px;z-index:5">
  <div style="width:44px;height:90px;border-radius:22px;background:#000;border:1px solid rgba(255,255,255,.12);display:flex;flex-direction:column;align-items:center;justify-content:space-around;padding:10px 0"><i style="width:10px;height:10px;border-radius:50%;background:#2a2a33"></i><i style="width:14px;height:14px;border-radius:50%;border:1.5px dashed #6aa9ff"></i></div>
  <span class="num" style="font-size:15px;font-weight:700">20:41</span>
  <svg width="20" height="14" viewBox="0 0 17 12" fill="currentColor"><path d="M8.5 2.2c2.5 0 4.8 1 6.5 2.6l1.2-1.2A10.8 10.8 0 0 0 8.5.5 10.8 10.8 0 0 0 .8 3.6L2 4.8a9.2 9.2 0 0 1 6.5-2.6zm0 3.4c1.6 0 3 .6 4.1 1.6l1.2-1.2a7.6 7.6 0 0 0-10.6 0l1.2 1.2c1.1-1 2.5-1.6 4.1-1.6zm0 3.4c.7 0 1.3.3 1.8.7L8.5 11.5 6.7 9.7c.5-.4 1.1-.7 1.8-.7z"/></svg>
  <span style="flex:1"></span>${b('back', back)}${b('plus')}</div>`;
}

// Eigenständiges App-Fenster: deckende Fläche, eigene Farbe oben, eigene Titelzeile.
// Mit `lead` (außen) zeigt Zeile 1 Schließen bzw. Zurück; innen übernimmt das die Duo-Spalte.
function eAppWindow({ left = 8, right = 8, top = 56, bottom = 8, radius = 36, lead, leadLabel = '', tile, title, sub, tint, actions = ['edit', 'more'], trail = '' }, content, footer = '') {
  const act = actions.map((a) => (a === 'edit' ? `<span class="pill" style="height:34px;padding:0 13px;border-radius:17px;color:var(--acc);font-size:13.5px">${icon('sparkle', 15, 2)}Edit</span>` : `<span class="rb">${icon(a, 18)}</span>`)).join('');
  const head = `<div style="display:flex;align-items:center;gap:12px">${tile}<div style="flex:1;min-width:0"><div style="font-size:${lead ? 25 : 22}px;font-weight:700;letter-spacing:-.02em">${title}</div><div style="font-size:13px;color:var(--fg2);margin-top:1px">${sub}</div></div>${trail}${lead ? '' : act}</div>`;
  return `<div class="appwin" style="position:absolute;left:${left}px;right:${right}px;top:${top}px;bottom:${bottom}px;border-radius:${radius}px">
  ${tint ? `<div style="position:absolute;left:0;right:0;top:0;height:170px;background:linear-gradient(color-mix(in srgb,${tint} 18%,transparent),transparent);pointer-events:none"></div>` : ''}
  <div style="position:relative;padding:${lead ? '14px 14px 14px' : '16px 18px 14px'}">
  ${lead ? `<div style="display:flex;align-items:center;gap:8px;margin-bottom:14px"><span class="rb">${icon(lead, lead === 'close' ? 16 : 19, 2.2)}</span>${leadLabel ? `<span style="font-size:15px;color:var(--fg2)">${leadLabel}</span>` : ''}<span style="flex:1"></span>${act}</div><div style="padding:0 4px">${head}</div>` : head}
  </div>
  <div style="position:relative;height:1px;background:var(--sep)"></div>
  <div style="position:relative;flex:1;min-height:0;overflow:hidden;padding:2px 16px 0">${content}</div>${footer}</div>`;
}

const DATE = 'Saturday, December 12';
function homeOuterContent(night, wall) {
  return `${wall || eWall(night)}${eSysBtn()}
<div style="position:absolute;left:0;right:0;top:126px;text-align:center"><div class="clock" style="font-size:88px">20:41</div><div style="font-size:16px;font-weight:600;margin-top:8px">${DATE}</div></div>
${ePrompt({ left: 18, right: 18, top: 262, h: 60 })}
${eChips('left:14px;right:14px;top:336px')}
<div style="position:absolute;left:0;right:0;bottom:30px;display:flex;justify-content:center">${eDock(night)}</div>`;
}
function homeOuterE(night, { wall, name } = {}) {
  const body = `<div class="e" style="position:absolute;inset:0">${homeOuterContent(night, wall)}${statusBar()}${homebar}</div>`;
  return ePage(name || `home-outer-e-${N(night)}`, night, 402, 874, body);
}

// Alternative: Eingabe unten in Daumenreichweite, Uhr links oben, kein Dock (Launcher-Knopf neben dem Feld).
function homeOuterThumbE(night) {
  const body = `<div class="e" style="position:absolute;inset:0">${eWall(night)}${statusBar()}${eSysBtn()}
<div style="position:absolute;left:24px;top:122px"><div class="clock" style="font-size:84px">20:41</div><div style="font-size:16px;font-weight:600;margin-top:8px;padding-left:3px">${DATE}</div></div>
${eChips('left:14px;right:14px;bottom:112px')}
${ePrompt({ left: 16, right: 84, bottom: 38, h: 60 })}
<span class="fr" style="position:absolute;right:16px;bottom:38px;width:60px;height:60px;border-radius:20px;display:flex;align-items:center;justify-content:center">${icon('grid', 24, 1.9)}</span>
${homebar}</div>`;
  return ePage(`home-outer-thumb-e-${N(night)}`, night, 402, 874, body);
}

function drawerE(night) {
  const body = `<div class="e" style="position:absolute;inset:0">${homeOuterContent(night)}
<div style="position:absolute;inset:0;background:${night ? 'rgba(4,6,20,.45)' : 'rgba(40,30,80,.18)'};-webkit-backdrop-filter:blur(3px);backdrop-filter:blur(3px)"></div>
<div class="fr2" style="position:absolute;left:0;top:0;bottom:0;width:322px;border-radius:0 34px 34px 0;border-left:0;padding:62px 14px 28px;display:flex;flex-direction:column;gap:2px;background:${night ? 'rgba(22,26,60,.82)' : 'rgba(255,255,255,.84)'}">${eSideContent(night, { close: true })}</div>
${statusBar()}${homebar}</div>`;
  return ePage(`drawer-outer-e-${N(night)}`, night, 402, 874, body);
}

function appsE(night) {
  const cell = (tile, label) => `<div style="width:80px;display:flex;flex-direction:column;align-items:center">${tile}<div class="lbl">${label}</div></div>`;
  const grid = (cells) => `<div style="display:flex;gap:9px;flex-wrap:wrap">${cells.join('')}</div>`;
  const head = (t, trail = '') => `<div style="display:flex;justify-content:space-between;align-items:center;font-size:13px;font-weight:600;color:var(--fg2);padding:22px 4px 12px">${t}${trail}</div>`;
  const body = `<div class="e" style="position:absolute;inset:0">${eWall(night)}${eVeil(night)}${statusBar()}${eSysBtn()}
<div style="position:absolute;left:74px;top:62px;font-size:28px;font-weight:700;letter-spacing:-.02em">Apps</div>
<span class="rb" style="position:absolute;right:18px;top:61px">${icon('close', 16, 2.2)}</span>
<div style="position:absolute;left:20px;right:20px;top:104px">
  ${head('Mini-apps', `<span style="display:flex;align-items:center;gap:4px;font-weight:500">${icon('sync', 13, 2)}synced 20:38</span>`)}
  ${grid([cell(stepsTile(62), 'Steps'), cell(newTile(night, 62), 'New')])}
  ${head('Shortcuts and links')}
  <div style="display:flex;gap:14px;align-items:center">${cell(addTile(night, 62), 'Add')}<div style="flex:1;font-size:13px;color:var(--fg2);line-height:1.4;margin-top:-18px">Shortcuts and links you add show up here. Pin them to the dock if you like.</div></div>
  ${head('System')}
  ${grid([cell(sysTile('gear', 62), 'Settings'), cell(sysTile('logs', 62), 'Logs')])}
</div>
${ePrompt({ left: 18, right: 18, bottom: 38, h: 56, ph: 'Find an app or ask Orbit' })}
${homebar}</div>`;
  return ePage(`apps-outer-e-${N(night)}`, night, 402, 874, body);
}

function stepsContent(night, big = 196) {
  const g = night ? '#5BE39A' : '#1FA463';
  return `<div style="display:flex;flex-direction:column;align-items:center;padding-top:22px">
  <div style="font-size:14px;font-weight:600;color:var(--fg2)">Today, Saturday</div>
  <div style="position:relative;width:${big}px;height:${big}px;margin-top:18px">${ring(big, 16, 0.684, g, { glow: false })}
    <div style="position:absolute;inset:0;display:flex;flex-direction:column;align-items:center;justify-content:center"><span style="color:${g}">${icon('walk', 24, 2.2)}</span><span class="num" style="font-size:44px;font-weight:700;letter-spacing:-.03em">6,843</span><span style="font-size:14px;color:var(--fg2)">of 10,000</span></div></div>
  <div style="align-self:stretch;margin-top:22px"><div style="display:flex;justify-content:space-between;align-items:baseline"><span style="font-size:16px;font-weight:600">68% of daily goal</span><span style="font-size:13px;color:var(--fg2)">Updated 20:38</span></div>
  <div style="height:8px;border-radius:4px;background:${night ? 'rgba(255,255,255,.1)' : 'rgba(29,25,52,.08)'};margin-top:10px;overflow:hidden"><i style="display:block;height:100%;width:68.4%;border-radius:4px;background:${g}"></i></div></div>
  <div class="card" style="align-self:stretch;margin-top:22px"><div class="row"><span style="color:var(--fg2);display:flex">${icon('widget', 20)}</span><div style="flex:1"><div style="font-size:15px;font-weight:600">Widget and Watch</div><div style="font-size:12.5px;color:var(--fg2)">Small, medium, Lock Screen, complication</div></div><span style="color:var(--fg3)">${icon('chevron', 17)}</span></div></div>
</div>`;
}
const stepsSub = 'Mini-app · synced 20:38';
function stepsE(night) {
  const body = `<div class="e" style="position:absolute;inset:0">${eWall(night)}${statusBar()}
${eAppWindow({ lead: 'close', tile: stepsTile(), title: 'Steps', sub: stepsSub, tint: night ? '#5BE39A' : '#1FA463' }, stepsContent(night))}
${homebar}</div>`;
  return ePage(`miniapp-steps-e-${N(night)}`, night, 402, 874, body);
}

function stepsInnerE(night) {
  const w = 1000, h = 704;
  const g = night ? '#5BE39A' : '#1FA463';
  const content = `<div style="display:flex;gap:28px;padding:24px 8px 0">
  <div style="position:relative;width:220px;height:220px;flex:none">${ring(220, 18, 0.684, g, { glow: false })}<div style="position:absolute;inset:0;display:flex;flex-direction:column;align-items:center;justify-content:center"><span style="color:${g}">${icon('walk', 24, 2.2)}</span><span class="num" style="font-size:46px;font-weight:700;letter-spacing:-.03em">6,843</span><span style="font-size:14px;color:var(--fg2)">of 10,000</span></div></div>
  <div style="flex:1;padding-top:16px"><div style="font-size:14px;font-weight:600;color:var(--fg2)">Today, Saturday</div><div style="font-size:30px;font-weight:700;letter-spacing:-.02em;margin-top:4px">68% of daily goal</div><div style="font-size:14px;color:var(--fg2);margin-top:4px">3,157 steps to go · updated 20:38</div>
  <div style="height:8px;border-radius:4px;background:${night ? 'rgba(255,255,255,.1)' : 'rgba(29,25,52,.08)'};margin-top:18px;overflow:hidden"><i style="display:block;height:100%;width:68.4%;border-radius:4px;background:${g}"></i></div>
  <div class="card" style="margin-top:22px"><div class="row"><span style="color:var(--fg2);display:flex">${icon('widget', 20)}</span><div style="flex:1"><div style="font-size:15px;font-weight:600">Widget and Watch</div><div style="font-size:12.5px;color:var(--fg2)">Small, medium, Lock Screen, complication</div></div><span style="color:var(--fg3)">${icon('chevron', 17)}</span></div></div></div></div>`;
  const body = `<div class="e" style="position:absolute;inset:0">${eWallIn(night)}${duoColumn({ back: true })}${eSidebar(night, 'steps')}
${eAppWindow({ left: 252 + 18, right: 64 + 12, top: 16, bottom: 16, radius: 28, tile: stepsTile(), title: 'Steps', sub: stepsSub, tint: g }, content)}</div>`;
  return ePage(`miniapp-steps-inner-e-${N(night)}`, night, w, h, body);
}

function homeInnerE(night) {
  const w = 1000, h = 704, side = 252, right = w - 64;
  const cx = side + (right - side) / 2;
  const body = `<div class="e" style="position:absolute;inset:0">${eWallIn(night)}${duoColumn()}${eSidebar(night, 'home')}
<div style="position:absolute;left:${side}px;width:${right - side}px;top:100px;text-align:center"><div class="clock" style="font-size:108px">20:41</div><div style="font-size:18px;font-weight:600;margin-top:10px">${DATE}</div></div>
${ePrompt({ left: cx - 250, width: 500, top: 268, h: 60 })}
${eChips(`left:${side + 20}px;width:${right - side - 40}px;top:344px`)}
<div style="position:absolute;left:${side}px;width:${right - side}px;bottom:22px;display:flex;justify-content:center">${eDock(night)}</div>
</div>`;
  return ePage(`home-inner-e-${N(night)}`, night, w, h, body);
}

const SLEEP = [6.9, 7.4, 6.2, 7.8, 7.1, 8.3, 5.9];
function sleepPreview(night, { ht = 92, wd = 220 } = {}) {
  const c = night ? '#A9A4FF' : '#5B55D6', max = 9;
  return `<div style="display:flex;align-items:flex-end;gap:${Math.round(wd / 40)}px;height:${ht}px">${SLEEP.map((v, i) => `<div style="flex:1;display:flex;flex-direction:column;align-items:center;gap:5px;height:100%;justify-content:flex-end"><i style="display:block;width:100%;height:${Math.round((v / max) * (ht - 18))}px;border-radius:5px;background:${c};opacity:${i === 6 ? 1 : 0.55}"></i><span style="font-size:10.5px;color:var(--fg3)">${'MTWTFSS'[i]}</span></div>`).join('')}</div>`;
}

function enKeyboard(night) {
  const kb = ['qwertyuiop', 'asdfghjkl', 'zxcvbnm'];
  return `<div style="position:absolute;left:0;right:0;bottom:0;height:262px;padding:8px 4px 0;background:${night ? 'rgba(10,12,32,.55)' : 'rgba(225,220,240,.6)'};-webkit-backdrop-filter:blur(30px);backdrop-filter:blur(30px)">
${kb.map((r, i) => `<div style="display:flex;gap:5px;justify-content:center;margin-bottom:10px;padding:0 ${[0, 18, 52][i]}px">${[...r].map((k) => `<span class="key" style="flex:1">${k}</span>`).join('')}</div>`).join('')}
<div style="display:flex;gap:6px;padding:0 2px"><span class="key f" style="width:86px">123</span><span class="key" style="flex:1;font-size:15px">space</span><span class="key" style="width:86px;font-size:15px;background:var(--acc);color:${night ? '#16122E' : '#fff'}">Go</span></div></div>`;
}

// Eingabe in Benutzung: Vorschläge beim Tippen (Bauen, Fragen, Befehle).
function promptTypingE(night) {
  const body = `<div class="e" style="position:absolute;inset:0">${eWall(night)}${eVeil(night)}${statusBar()}
${ePrompt({ left: 16, right: 94, top: 60, h: 54, text: 'Show how I slept this week', focused: true, fs: 16 })}
<span style="position:absolute;right:18px;top:76px;font-size:16px;font-weight:600;color:var(--acc)">Cancel</span>
<div style="position:absolute;left:16px;right:16px;top:124px">
  <div class="kind">Build</div>
  <div class="card" style="padding:14px">
    <div style="display:flex;align-items:center;gap:8px;font-size:13px;font-weight:600;color:var(--acc)">${icon('sparkle', 16)}Suggested mini-app</div>
    <div style="display:flex;align-items:center;gap:14px;margin-top:12px">
      <div class="card" style="width:104px;height:78px;padding:8px 8px 4px;flex:none">${sleepPreview(night, { ht: 64, wd: 88 })}</div>
      <div style="flex:1"><div style="font-size:17px;font-weight:700">Sleep this week</div><div style="font-size:12.5px;color:var(--fg2);margin-top:2px;line-height:1.4">Your last 7 nights as a bar chart. Uses Health › Sleep.</div></div></div>
    <div style="display:flex;gap:8px;margin-top:14px"><span class="btn pri" style="flex:1">Build it</span><span class="btn sek" style="flex:1">Customize</span></div>
  </div>
  <div class="kind">Ask</div>
  <div class="card"><div class="row"><span class="ibox" style="background:var(--acc);color:${night ? '#16122E' : '#fff'}">${icon('sparkle', 17)}</span><div style="flex:1"><div style="font-size:15px;font-weight:600">Just answer</div><div style="font-size:12.5px;color:var(--fg2)">Reply once, without building an app</div></div><span class="pill">Ask</span></div></div>
  <div style="display:flex;gap:8px;margin-top:14px">${['/new', '/ask', '/settings', '/logs'].map((c) => `<span class="ek" style="height:28px;padding:0 10px;font-size:12.5px">${c}</span>`).join('')}</div>
</div>
${enKeyboard(night)}${homebar}</div>`;
  return ePage(`prompt-typing-e-${N(night)}`, night, 402, 874, body);
}

// Antwort und Bauen: Orbit antwortet, baut die Mini-App sichtbar und zeigt eine echte Vorschau.
function promptReplyE(night) {
  const done = `<span class="chk" style="background:var(--ok);color:#fff">${icon('check', 13, 2.8)}</span>`;
  const busy = `<span class="chk"><svg width="20" height="20" viewBox="0 0 20 20"><circle cx="10" cy="10" r="7.5" fill="none" stroke="var(--acc)" stroke-opacity=".25" stroke-width="2.2"/><path d="M10 2.5a7.5 7.5 0 0 1 7.5 7.5" fill="none" stroke="var(--acc)" stroke-width="2.2" stroke-linecap="round"/></svg></span>`;
  const step = (st, t) => `<div style="display:flex;align-items:center;gap:10px;font-size:13.5px;padding:5px 0;${st === busy ? 'color:var(--fg)' : 'color:var(--fg2)'}">${st}${t}</div>`;
  const body = `<div class="e" style="position:absolute;inset:0">${eWall(night)}${eVeil(night)}${statusBar()}
<div style="position:absolute;left:16px;right:16px;top:58px;display:flex;align-items:center;gap:8px"><span class="rb">${icon('back', 19, 2.2)}</span><span style="font-size:15px;color:var(--fg2)">Home</span><span style="flex:1"></span><span class="rb">${icon('more', 18)}</span></div>
<div style="position:absolute;left:16px;right:16px;top:112px;display:flex;flex-direction:column;gap:14px">
  <div style="display:flex;justify-content:flex-end"><div class="bub">Show how I slept this week</div></div>
  <div style="display:flex;gap:10px;font-size:15px;line-height:1.45"><span style="flex:none;margin-top:1px">${logo(20)}</span><span>You slept <b>7 h 05 min</b> on average, with Friday the shortest night. I’m building a Sleep mini-app so you can keep an eye on it.</span></div>
  <div class="card" style="padding:14px">
    <div style="display:flex;align-items:center;gap:12px">${sleepTile(42)}<div style="flex:1"><div style="font-size:17px;font-weight:700">Sleep</div><div style="font-size:12.5px;color:var(--acc);font-weight:600">New mini-app · building</div></div></div>
    <div class="card" style="margin-top:12px;padding:12px 14px"><div style="display:flex;justify-content:space-between;align-items:baseline"><span style="font-size:12.5px;font-weight:600;color:var(--fg2)">This week</span><span class="num" style="font-size:20px;font-weight:700">7 h 05 min <span style="font-size:12px;font-weight:500;color:var(--fg2)">avg</span></span></div><div style="margin-top:10px">${sleepPreview(night, { ht: 96, wd: 300 })}</div></div>
    <div style="margin-top:10px">${step(done, 'Wrote the manifest · 5 components')}${step(done, 'Checked against the component catalog')}${step(done, 'Health › Sleep: access allowed')}${step(busy, 'Adding to Apps')}</div>
    <div style="display:flex;gap:8px;margin-top:12px"><span class="btn pri" style="flex:1;opacity:.45">Open Sleep</span><span class="btn sek" style="flex:1">Change</span></div>
  </div>
</div>
${ePrompt({ left: 14, right: 14, bottom: 34, h: 54, ph: 'Reply or change Sleep…' })}
${homebar}</div>`;
  return ePage(`prompt-reply-e-${N(night)}`, night, 402, 874, body);
}

function settingsE(night) {
  const row = (ib, label, val = '', { chev = true, sub = '' } = {}) => `<div class="row" style="padding:10px 12px">${ib}<div style="flex:1;min-width:0"><div style="font-size:15px">${label}</div>${sub ? `<div style="font-size:12px;color:var(--fg2)">${sub}</div>` : ''}</div>${val}${chev ? `<span style="color:var(--fg3);display:flex">${icon('chevron', 15)}</span>` : ''}</div>`;
  const ib = (ic, c) => `<span class="ibox" style="background:${c}">${icon(ic, 17, 2)}</span>`;
  const v = (t, on = true) => `<span style="font-size:13px;color:var(--fg2);display:flex;align-items:center;gap:6px">${on ? '<i class="dot"></i>' : ''}${t}</span>`;
  const thumb = `<span style="position:relative;width:30px;height:44px;border-radius:7px;overflow:hidden;flex:none;border:1px solid var(--line)">${eWall(night, 30, 44)}</span>`;
  const content = `<div class="eh">Connections</div><div class="card">${row(ib('sync', '#4C7BE0'), 'Executor', v('Synced 20:38'))}${row(ib('sparkle', '#7A5CF0'), 'AI providers and models', v('Connected'))}${row(ib('heart', '#E0577A'), 'Data access', v('5 of 7 sources'))}</div>
<div class="eh">Wallpaper</div><div class="card">${row(thumb, 'Bergsee', '', { sub: 'Dusk by day, blue hour at night' })}${row(ib('photo', '#3FA7A0'), 'Use a photo from Photos', '<span class="tog"><i></i></span>', { chev: false })}</div>
<div class="foot">Apps can’t read the iOS wallpaper, so Orbit can use a photo you pick instead.</div>
<div class="eh">On other screens</div><div class="card">${row(ib('widget', '#5D5888'), 'Widgets', v('Ready'))}${row(ib('watch', '#5D5888'), 'Watch', v('Connected'))}</div>
<div class="eh">Diagnostics</div><div class="card">${row(ib('logs', '#6B6880'), 'Logs')}</div>`;
  const body = `<div class="e" style="position:absolute;inset:0">${eWall(night)}${statusBar()}
${eAppWindow({ lead: 'close', actions: [], tile: sysTile('gear'), title: 'Settings', sub: 'Orbit 0.1.0 (1) · iPhone Duo' }, content)}
${homebar}</div>`;
  return ePage(`settings-outer-e-${N(night)}`, night, 402, 874, body);
}

function settingsPageE(kind, night) {
  const cfg = {
    widgets: {
      ic: 'widget', title: 'Widgets', sub: 'Mini-apps on the Home Screen and Lock Screen', st: eStatus('Ready', 'ok'),
      content: `<div class="eh">Home Screen</div>${eSteps(['Touch and hold an empty area of the Home Screen, tap “Edit”, then “Add Widget”.', 'Search for “Orbit” and choose the “Mini-app” widget in the size you want.', 'Touch and hold the widget, tap “Edit Widget” and choose the mini-app.'])}
<div class="eh">Lock Screen</div>${eSteps(['Touch and hold the Lock Screen, tap “Customize”, then “Lock Screen”.', 'Tap the widget area and choose the “Mini-app” widget under “Orbit”.', 'Tap the widget and choose the mini-app.'])}
<div class="eh">Mini-apps with a widget</div><div class="card"><div class="row">${stepsTile(32)}<span style="flex:1;font-size:15px;font-weight:600">Steps</span><span class="pill" style="color:var(--acc)">Preview</span></div></div>`,
    },
    watch: {
      ic: 'watch', title: 'Watch', sub: 'Orbit on Apple Watch', st: eStatus('Connected', 'ok'),
      content: `<div class="eh">Status</div><div class="card"><div class="row"><span style="flex:1;font-size:15px">Status</span>${eStatus('Connected', 'ok')}</div><div class="row" style="font-size:14px;color:var(--fg2)">Orbit is installed on your Apple Watch.</div></div>
<div class="eh">“Steps” complication</div><div class="card"><div class="row" style="gap:14px"><div style="position:relative;width:54px;height:54px;flex:none;border-radius:50%;background:#000">${ring(54, 6, 0.684, '#5BE39A', { glow: false })}<span style="position:absolute;inset:0;display:flex;align-items:center;justify-content:center;color:#5BE39A">${icon('walk', 20, 2.2)}</span></div><span style="font-size:14px;color:var(--fg2);line-height:1.4">Shows today’s steps and your progress toward the daily goal on the watch face.</span></div></div>
<div style="height:10px"></div>${eSteps(['Touch and hold the watch face and tap “Edit”.', 'Swipe to the complications and tap a slot.', 'Under “Orbit”, choose “Steps” and press the Digital Crown.'])}`,
    },
  }[kind];
  const body = `<div class="e" style="position:absolute;inset:0">${eWall(night)}${statusBar()}
${eAppWindow({ lead: 'back', leadLabel: 'Settings', actions: [], tile: sysTile(cfg.ic), title: cfg.title, sub: cfg.sub, trail: cfg.st }, cfg.content)}
${homebar}</div>`;
  return ePage(`settings-${kind}-e-${N(night)}`, night, 402, 874, body);
}

function widgetsE(night) {
  const g = night ? '#5BE39A' : '#1FA463';
  const wbg = night ? 'rgba(20,24,56,.62)' : 'rgba(255,255,255,.78)';
  const tile = (x, y, wd, inner, label) => `<div class="fr2" style="position:absolute;left:${x}px;top:${y}px;width:${wd}px;height:170px;border-radius:24px;padding:16px;background:${wbg}">${inner}</div><div style="position:absolute;left:${x}px;width:${wd}px;top:${y + 176}px;text-align:center;font-size:12px;font-weight:500;color:#fff;text-shadow:0 1px 3px rgba(0,0,0,.35)">${label}</div>`;
  const small = `<div style="display:flex;justify-content:space-between;align-items:flex-start"><div style="position:relative;width:64px;height:64px">${ring(64, 8, 0.684, g, { glow: false })}<span style="position:absolute;inset:0;display:flex;align-items:center;justify-content:center;color:${g}">${icon('walk', 22, 2.2)}</span></div><span style="font-size:12px;font-weight:600;color:var(--fg2)">68%</span></div><div style="margin-top:14px;font-size:13px;font-weight:600;color:var(--fg2)">Steps</div><div class="num" style="font-size:28px;font-weight:700;letter-spacing:-.02em">6,843</div>`;
  const empty = `<div style="height:100%;display:flex;flex-direction:column;justify-content:space-between"><span class="app" style="width:40px;height:40px;border-radius:12px;background:${night ? 'rgba(255,255,255,.1)' : 'rgba(106,77,240,.1)'};color:var(--acc)">${icon('grid', 20)}</span><div><div style="font-size:15px;font-weight:700">Mini-app</div><div style="font-size:12px;color:var(--fg2);line-height:1.35;margin-top:2px">Touch and hold to choose a mini-app.</div></div></div>`;
  const medium = `<div style="display:flex;gap:18px;align-items:center;height:100%"><div style="position:relative;width:118px;height:118px;flex:none">${ring(118, 13, 0.684, g, { glow: false })}<div style="position:absolute;inset:0;display:flex;flex-direction:column;align-items:center;justify-content:center"><span style="color:${g}">${icon('walk', 20, 2.2)}</span><span class="num" style="font-size:20px;font-weight:700">68%</span></div></div>
  <div style="flex:1"><div style="font-size:13px;font-weight:600;color:var(--fg2)">Steps</div><div class="num" style="font-size:34px;font-weight:700;letter-spacing:-.02em">6,843</div><div style="font-size:13px;color:var(--fg2)">of 10,000</div><div style="height:6px;border-radius:3px;background:${night ? 'rgba(255,255,255,.12)' : 'rgba(29,25,52,.08)'};margin-top:12px;overflow:hidden"><i style="display:block;height:100%;width:68.4%;background:${g}"></i></div><div style="font-size:11.5px;color:var(--fg3);margin-top:6px">Updated 20:38</div></div></div>`;
  const body = `<div class="e" style="position:absolute;inset:0">${eWall(night)}${statusBar()}
${tile(24, 84, 170, small, 'Orbit')}${tile(208, 84, 170, empty, 'Orbit')}${tile(24, 310, 354, medium, 'Orbit')}
<div class="fr" style="position:absolute;left:12px;right:12px;bottom:18px;height:96px;border-radius:34px;display:flex;align-items:center;justify-content:space-around;padding:0 14px">${['#7C7AE8', '#5BC0EB', '#F2A65A', '#9AD48A'].map((c) => `<span style="width:62px;height:62px;border-radius:16px;background:linear-gradient(160deg,${c},color-mix(in srgb,${c} 60%,#2b2850));opacity:.85"></span>`).join('')}</div>
<div class="homebar" style="background:#fff"></div></div>`;
  return ePage(`widgets-e-${N(night)}`, night, 402, 874, body);
}

function lockE(night) {
  const v = 'rgba(255,255,255,.92)', sh = 'text-shadow:0 1px 8px rgba(40,20,80,.35)', acc = night ? 'rgba(255,255,255,.18)' : 'rgba(40,28,90,.26)';
  const body = `<div class="e" style="position:absolute;inset:0;color:#fff">${eWall(night)}${statusBar().replace('class="status"', 'class="status" style="color:#fff"')}
<div style="position:absolute;left:0;right:0;top:96px;text-align:center;${sh}">
  <div style="font-size:18px;font-weight:600;display:inline-flex;align-items:center;gap:7px;color:${v}">Sat, Dec 12 <span style="opacity:.7">·</span> ${icon('walk', 16, 2.2)} 6,843 steps</div>
  <div class="clock" style="font-size:104px;color:#fff;margin-top:2px;font-weight:700">20:41</div>
</div>
<div style="position:absolute;left:0;right:0;top:262px;display:flex;justify-content:center;gap:14px">
  <div style="position:relative;width:72px;height:72px;border-radius:50%;background:${acc};-webkit-backdrop-filter:blur(14px);backdrop-filter:blur(14px)"><svg width="72" height="72" viewBox="0 0 72 72" style="position:absolute;inset:0;transform:rotate(135deg)"><circle cx="36" cy="36" r="29" fill="none" stroke="rgba(255,255,255,.3)" stroke-width="6" stroke-linecap="round" stroke-dasharray="${2 * Math.PI * 29 * 0.75} 999"/><circle cx="36" cy="36" r="29" fill="none" stroke="#fff" stroke-width="6" stroke-linecap="round" stroke-dasharray="${2 * Math.PI * 29 * 0.75 * 0.684} 999"/></svg><div style="position:absolute;inset:0;display:flex;flex-direction:column;align-items:center;justify-content:center">${icon('walk', 18, 2.3)}<span class="num" style="font-size:12px;font-weight:700">6,843</span></div></div>
  <div style="width:170px;height:72px;border-radius:18px;background:${acc};-webkit-backdrop-filter:blur(14px);backdrop-filter:blur(14px);padding:10px 12px">
    <div style="display:flex;align-items:center;gap:6px;font-size:13px;font-weight:700">${icon('walk', 14, 2.3)}Steps</div><div class="num" style="font-size:22px;font-weight:700;line-height:1.1">6,843</div>
    <div style="height:5px;border-radius:3px;background:rgba(255,255,255,.3);margin-top:5px"><i style="display:block;height:100%;width:68.4%;border-radius:3px;background:#fff"></i></div></div>
</div>
<div style="position:absolute;left:46px;right:46px;bottom:52px;display:flex;justify-content:space-between">${['flash', 'camera'].map((i) => `<span style="width:50px;height:50px;border-radius:50%;background:${acc};-webkit-backdrop-filter:blur(14px);backdrop-filter:blur(14px);display:flex;align-items:center;justify-content:center">${icon(i, 22)}</span>`).join('')}</div>
<div class="homebar" style="background:#fff"></div></div>`;
  return ePage(`lockscreen-e-${N(night)}`, night, 402, 874, body);
}

function watchE() {
  const g = '#5BE39A';
  const face = (inner, bg = '#000') => `<div style="width:200px;height:244px;border-radius:52px;padding:10px;background:linear-gradient(160deg,#3a3a46,#15151c);box-shadow:0 20px 40px rgba(0,0,0,.4)"><div style="position:relative;width:180px;height:224px;border-radius:42px;overflow:hidden;background:${bg};color:#fff">${inner}</div></div>`;
  const app = `<div style="position:absolute;left:14px;top:12px;font-size:13px;font-weight:600;color:${g}">Steps</div><div style="position:absolute;right:14px;top:12px;font-size:13px;font-weight:600">20:41</div>
  <div style="position:absolute;left:30px;top:44px;width:120px;height:120px">${ring(120, 13, 0.684, g, { glow: false })}<div style="position:absolute;inset:0;display:flex;flex-direction:column;align-items:center;justify-content:center"><span style="color:${g}">${icon('walk', 18, 2.3)}</span><span class="num" style="font-size:26px;font-weight:700">6,843</span></div></div>
  <div style="position:absolute;left:0;right:0;top:176px;text-align:center;font-size:13px;color:rgba(255,255,255,.7)">of 10,000 · 68%</div>`;
  const wf = `<div style="position:absolute;inset:0">${bergsee(180, 224, { night: true, hy: 224 * 0.62, sunX: 0.7, sunH: 0.5, ampScale: 0.6 })}</div>
  <div class="clock" style="position:absolute;right:16px;top:18px;font-size:44px;color:#fff;text-shadow:0 1px 6px rgba(0,0,0,.4)">20:41</div>
  <div style="position:absolute;left:14px;bottom:16px;width:50px;height:50px;border-radius:50%;background:rgba(0,0,0,.55)">${ring(50, 5, 0.684, g, { glow: false })}<span style="position:absolute;inset:0;display:flex;align-items:center;justify-content:center;color:${g}">${icon('walk', 18, 2.3)}</span></div>
  <div style="position:absolute;left:72px;right:12px;bottom:22px;height:38px;border-radius:12px;background:rgba(0,0,0,.45);padding:5px 9px;font-size:11px;line-height:1.25"><div style="color:${g};font-weight:700">Steps</div><div class="num" style="font-size:14px;font-weight:700">6,843</div></div>`;
  const body = `<div class="e" style="position:absolute;inset:0">${bergsee(620, 400, { night: true, hy: 400 * 0.62, sunX: 0.75, sunH: 0.5 })}
<div style="position:absolute;inset:0;background:rgba(8,10,28,.35)"></div>
<div style="position:absolute;left:0;right:0;top:56px;display:flex;justify-content:center;gap:60px">${face(app)}${face(wf)}</div>
<div style="position:absolute;left:0;right:0;bottom:24px;display:flex;justify-content:center;gap:60px;font-size:13px;font-weight:600;color:rgba(255,255,255,.85)"><span style="width:200px;text-align:center">Orbit app: Steps</span><span style="width:200px;text-align:center">Watch face with complication</span></div></div>`;
  return ePage('watch-e', true, 620, 400, body);
}

// Übersichtsblatt mit gemischten Größen: Reihen gleicher Höhe.
function overview(name, title, sub, rows) {
  const pad = 60, gap = 34;
  let y = 120, html = '', maxW = 0;
  for (const row of rows) {
    let x = pad;
    const rh = row.h;
    html += `<div style="position:absolute;left:${pad}px;top:${y}px;font-size:15px;font-weight:700;color:var(--label2)">${row.title}</div>`;
    y += 30;
    for (const it of row.items) {
      const s = rh / it.h, cw = it.w * s;
      html += `<div style="position:absolute;left:${x}px;top:${y}px;width:${cw}px;height:${rh}px;border-radius:${it.w > 800 ? 14 : it.w > 500 ? 18 : 28}px;overflow:hidden;box-shadow:0 16px 40px rgba(0,0,0,.45)"><iframe src="${it.name}.html" width="${it.w}" height="${it.h}" style="border:0;transform:scale(${s});transform-origin:0 0"></iframe></div>
<div style="position:absolute;left:${x}px;width:${cw}px;top:${y + rh + 10}px;font-size:13px;font-weight:600;text-align:center">${it.label}</div>`;
      x += cw + gap;
    }
    maxW = Math.max(maxW, x - gap + pad);
    y += rh + 56;
  }
  const body = `<div style="position:absolute;inset:0;background:#0d0e16"></div>
<div style="position:absolute;left:${pad}px;top:36px"><div style="font-size:26px;font-weight:800">${title}</div><div style="font-size:15px;color:var(--label2);margin-top:4px">${sub}</div></div>${html}`;
  return page(name, Math.round(maxW), Math.round(y), 'dark', body, '', false);
}

// Ältere Runden (A–D, C-Themen, sechs Hintergründe): nur mit ALL=1, um das Repo schlank zu halten.
function archivePages() {
  const outerB = homeOuter('dark');
  const innerB = inner('dark');
  const outerC = ['nacht', 'glut', 'papier'].map(homeOuterC);
  const innerC = homeInnerC('nacht');
  const outerBC = homeOuterBC();
  const innerBC = homeInnerBC();
  const textB = 'Atmosphärischer Horizont, Glas, Mono-Labels und Slash-Befehle.';
  const textC = 'Kachelwerk: gleichmäßige Abstände, klare Rahmen, fokussierte Kachel, Launcher, Mono durchgehend, Themen.';
  const textBC = 'Horizont-Kopf von B mit dem Kachelraster, den Rahmen und der Leiste von C.';
  const outerD = ['d1', 'd2'].map((v) => homeOuterD(v, 'dark'));
  const innerD = ['d1', 'd2'].map((v) => homeInnerD(v, 'dark'));
  const textD1 = 'Reines Schwarz-Weiß, keine Rahmen um Gruppen, nur Typografie und Haarlinien.';
  const textD2 = 'Ein Signal-Orange, nummerierte Mono-Labels, Gruppen als Panels mit Haarlinie.';
  const textBCs = 'Zum Vergleich: Horizont-Kopf, Glas und Kachelraster.';
  const outerWP = wallpapers.map((wp) => homeOuterBC(wp));
  const innerWP = wallpapers.map((wp) => homeInnerBC(wp));
  return [
    compare('compare-wallpaper-outer', 'Orbit · B+C mit sechs Hintergründen · äußeres Display', 'Gleiche Struktur, nur der Hintergrund wechselt. Alle Motive sind selbst erzeugtes SVG.', wallpapers.map((wp, i) => [outerWP[i].name, wp.name, wp.text]), 402, 874, 0.6, 6),
    compare('compare-wallpaper-inner', 'Orbit · B+C mit sechs Hintergründen · inneres Display (1000 × 704 pt)', 'Gleiche Struktur, rechts die System-Statusspalte', wallpapers.map((wp, i) => [innerWP[i].name, wp.name, wp.text]), 1000, 704, 0.5, 3),
    ...outerWP, ...innerWP,
    compare('compare-outer-d', 'Orbit · Richtung D · äußeres Display', 'D1 und D2 im Vergleich zu B+C, gleicher Inhalt', [[outerD[0].name, 'D1 · Monochrom', textD1], [outerD[1].name, 'D2 · Signal', textD2], [outerBC.name, 'B+C · Horizont-Kacheln', textBCs]], 402, 874, 0.8, 3),
    compare('compare-inner-d', 'Orbit · Richtung D · inneres Display (1000 × 704 pt)', 'D1 und D2 im Vergleich zu B+C, rechts die System-Statusspalte', [[innerD[0].name, 'D1 · Monochrom', textD1], [innerD[1].name, 'D2 · Signal', textD2], [innerBC.name, 'B+C · Horizont-Kacheln', textBCs]], 1000, 704, 0.5, 3),
    ...outerD, ...innerD,
    homeOuterD('d1', 'light'), homeOuterD('d2', 'light'), homeInnerD('d1', 'light'), homeInnerD('d2', 'light'),
    stepsD('d2', 'dark'), stepsD('d2', 'light'),
    compare('compare-outer-dark', 'Orbit · äußeres Display', 'Drei Varianten, gleicher Inhalt', [[outerB.name, 'B · Horizont-Konsole', textB], [outerC[0].name, 'C · Kachelwerk', textC], [outerBC.name, 'B+C · Horizont-Kacheln', textBC]], 402, 874, 0.8, 3),
    compare('compare-inner-dark', 'Orbit · inneres Display (1000 × 704 pt)', 'Drei Varianten, gleicher Inhalt, rechts die System-Statusspalte', [[innerB.name, 'B · Horizont-Konsole', textB], [innerC.name, 'C · Kachelwerk', textC], [innerBC.name, 'B+C · Horizont-Kacheln', textBC]], 1000, 704, 0.5, 3),
    compare('compare-themes-c', 'Orbit · Variante C mit drei Themen', 'Ein Thema färbt App, Widgets und Watch gleich. Wechsel per /thema.', outerC.map((p, i) => [p.name, ['Nacht', 'Glut', 'Papier'][i], ['kühles Blau, dunkel', 'warmes Orange, dunkel', 'Violett auf Papier, hell'][i]]), 402, 874, 0.8, 3),
    outerB, homeOuter('light'),
    steps('dark'),
    command('dark'),
    inner('light'), innerB,
    widgets('dark'),
    lock('dark'),
    watch(),
    ...outerC, innerC, outerBC, innerBC,
  ];
}

function finalPages() {
  const both = (fn) => [fn(false), fn(true)];
  const home = both((n) => homeOuterE(n)), drawer = both(drawerE), apps = both(appsE), steps = both(stepsE), typing = both(promptTypingE), reply = both(promptReplyE), settings = both(settingsE);
  const inner = both(homeInnerE), stepsIn = both(stepsInnerE), thumb = both(homeOuterThumbE);
  const sPages = ['widgets', 'watch'].map((k) => both((n) => settingsPageE(k, n)));
  const widg = both(widgetsE), lock = both(lockE), watch = watchE();
  const walls = altWalls.filter((a) => a.fn).map((a) => ({ ...a, pages: both((n) => homeOuterE(n, { wall: a.fn(402, 874, { night: n }), name: `wall-${a.key}-${N(n)}` })) }));
  const phoneRow = (i, t) => ({ title: t, h: 437, items: [[home, 'Home'], [drawer, 'Drawer: status, settings'], [apps, 'Apps'], [steps, 'Mini-app window'], [typing, 'Prompt: typing'], [reply, 'Prompt: reply, build'], [settings, 'Settings']].map(([p, l]) => ({ ...p[i], label: l })) });
  const sheet = overview('overview-e', 'Orbit · E Bergsee · Orbit OS', 'Prompt first, settings and status behind the Orbit button, mini-apps as standalone app windows. Light and night.', [
    phoneRow(0, 'Outer display · light'),
    phoneRow(1, 'Outer display · night'),
    { title: 'Inner display (1000 × 704 pt) · sidebar, Duo system column with back and +', h: 300, items: [{ ...inner[0], label: 'Home · light' }, { ...inner[1], label: 'Home · night' }, { ...stepsIn[0], label: 'Steps window · light' }, { ...stepsIn[1], label: 'Steps window · night' }] },
    { title: 'Alternative home layout, Settings pages, widgets, Lock Screen, Watch', h: 360, items: [{ ...thumb[0], label: 'Alt home: prompt at bottom' }, { ...thumb[1], label: 'Alt home · night' }, { ...sPages[0][0], label: 'Settings › Widgets' }, { ...sPages[1][1], label: 'Settings › Watch' }, { ...widg[0], label: 'Home Screen widgets' }, { ...lock[1], label: 'Lock Screen' }, { ...watch, label: 'Watch app and complication' }] },
  ]);
  const wallSheet = overview('overview-wallpapers', 'Orbit · wallpaper options', 'The polished home on each wallpaper, light and night. Bergsee stays the default until you pick one.', [
    { title: 'Light', h: 560, items: [{ ...home[0], label: 'Bergsee (current)' }, ...walls.map((a) => ({ ...a.pages[0], label: a.name }))] },
    { title: 'Night', h: 560, items: [{ ...home[1], label: 'Bergsee (current)' }, ...walls.map((a) => ({ ...a.pages[1], label: a.name }))] },
  ]);
  return [sheet, wallSheet, ...home, ...drawer, ...apps, ...steps, ...typing, ...reply, ...settings, ...inner, ...stepsIn, ...thumb, ...sPages.flat(), ...widg, ...lock, watch, ...walls.flatMap((a) => a.pages), ...fPages()];
}
// ── F · Horizon: frische Alternative. Planet-Hintergrund, feste Flächen statt Milchglas, dünne Typografie,
// runde App-Symbole auf einem Bogen, Eingabe unten. Eigene Dateien (*-f-*), Bergsee/E bleibt unberührt. ──
const fCss = (night) => `
.f{--fg:${night ? '#F4F2FA' : '#16141F'};--fg2:${night ? 'rgba(244,242,250,.66)' : 'rgba(22,20,31,.6)'};--fg3:${night ? 'rgba(244,242,250,.4)' : 'rgba(22,20,31,.38)'};
--surf:${night ? '#11121C' : '#FFFFFF'};--surf2:${night ? '#1A1B28' : '#F3F2F7'};--hair:${night ? 'rgba(255,255,255,.09)' : 'rgba(22,20,31,.08)'};
--acc:${night ? '#FF8A65' : '#E8572F'};--ok:${night ? '#5BE39A' : '#1FA463'};color:var(--fg);font-family:"Inter","Liberation Sans",sans-serif}
.f .solid{background:var(--surf);box-shadow:0 18px 50px ${night ? 'rgba(0,0,0,.5)' : 'rgba(30,20,60,.18)'}}
.f .thin{font-weight:200;letter-spacing:-.04em;font-variant-numeric:tabular-nums;line-height:.9}
.f .cap{font-size:11.5px;font-weight:600;letter-spacing:.14em;text-transform:uppercase;color:var(--fg2)}
.f .ci{border-radius:50%;display:flex;align-items:center;justify-content:center;flex:none;color:#fff}
.f .row{display:flex;align-items:center;gap:12px;padding:13px 0;border-bottom:1px solid var(--hair)}
.f .dot{width:7px;height:7px;border-radius:50%;background:var(--ok);display:inline-block}
.f .btn{display:inline-flex;align-items:center;justify-content:center;gap:8px;height:46px;border-radius:23px;font-size:15px;font-weight:600}
.f .btn.pri{background:var(--fg);color:var(--surf)}.f .btn.sek{background:var(--surf2);color:var(--fg)}
.f .sug{display:flex;align-items:center;gap:12px;padding:12px 0;border-bottom:1px solid var(--hair);font-size:15.5px}
.f .caret2{display:inline-block;width:2px;height:20px;background:var(--acc);vertical-align:-4px;margin-left:2px}
`;
const fPage = (name, night, w, h, body) => page(name, w, h, night ? 'dark' : 'light', body, fCss(night), false);
const fWall = (night, w = 402, h = 874) => orbit(w, h, { night });
const fApp = (ic, c, s = 56, sw = 2) => `<span class="ci" style="width:${s}px;height:${s}px;background:${c}">${icon(ic, Math.round(s * 0.44), sw)}</span>`;
const fSteps = (s) => fApp('walk', 'linear-gradient(160deg,#6BE59B,#1FAE6A)', s, 2.1);
const fSleep = (s) => fApp('moon', 'linear-gradient(160deg,#9C98FF,#4B44C9)', s);
const fSys = (ic, s) => fApp(ic, 'linear-gradient(160deg,#5D5888,#35315C)', s, 1.9);
const fMenu = (style) => `<span class="solid" style="position:absolute;${style};width:44px;height:44px;border-radius:50%;display:flex;align-items:center;justify-content:center;box-shadow:none;background:color-mix(in srgb,var(--surf) 80%,transparent)">${logo(22)}</span>`;
function fPrompt({ style, text = '', ph = 'What do you want to do?', h = 60 }) {
  return `<div class="solid" style="position:absolute;${style};height:${h}px;border-radius:${h / 2}px;display:flex;align-items:center;gap:12px;padding:0 8px 0 22px;font-size:17px">
  ${text ? `<span style="flex:1;white-space:nowrap;overflow:hidden">${text}<i class="caret2"></i></span>` : `<span style="flex:1;color:var(--fg2)">${ph}</span>`}
  <span class="ci" style="width:${h - 16}px;height:${h - 16}px;background:var(--acc)">${icon(text ? 'up' : 'sparkle', 20, 2.3)}</span></div>`;
}
// Apps sitzen auf einem flachen Bogen, wie Monde auf einer Umlaufbahn.
function fArc(night, cx, y, items, { rx = 150, s = 52 } = {}) {
  const n = items.length;
  return `<svg style="position:absolute;left:${cx - rx - 30}px;top:${y - 30}px" width="${2 * rx + 60}" height="90"><path d="M10 70 Q${rx + 30} -10 ${2 * rx + 50} 70" fill="none" stroke="${night ? 'rgba(255,255,255,.25)' : 'rgba(22,20,31,.18)'}" stroke-dasharray="2 5"/></svg>
${items.map(([tile, label], i) => { const t = n === 1 ? 0.5 : i / (n - 1), x = cx - rx * 0.8 + t * rx * 1.6, yy = y + 22 - Math.sin(Math.PI * t) * 34; return `<div style="position:absolute;left:${x - 40}px;top:${yy - s / 2}px;width:80px;display:flex;flex-direction:column;align-items:center">${tile}<span style="font-size:12px;font-weight:500;margin-top:6px;text-shadow:0 1px 6px ${night ? 'rgba(0,0,0,.6)' : 'rgba(255,255,255,.7)'}">${label}</span></div>`; }).join('')}`;
}
const fArcItems = (s) => [[fApp('grid', 'linear-gradient(160deg,#4A4670,#2B2848)', s, 1.9), 'Apps'], [fSteps(s), 'Steps'], [`<span class="ci" style="width:${s}px;height:${s}px;border:1.5px dashed var(--fg3);color:var(--fg2)">${icon('plus', 22, 2)}</span>`, 'New']];
const FSUG = ['How did I sleep?', 'Build a mini-app'];
const fHomebar = '<div class="homebar" style="background:var(--fg)"></div>';

function fHomeOuter(night, drawer = false) {
  const side = `<div class="solid" style="position:absolute;left:0;top:0;bottom:0;width:318px;border-radius:0 30px 30px 0;padding:66px 24px 30px;display:flex;flex-direction:column">
  <div style="display:flex;align-items:center;gap:10px;font-size:20px;font-weight:600">${logo(24)}Orbit<span style="flex:1"></span>${icon('close', 18, 2)}</div>
  <div style="margin-top:26px;display:flex;flex-direction:column;gap:4px;font-size:26px;font-weight:300;letter-spacing:-.02em">${['Home', 'Apps', 'Logs', 'Settings'].map((t, i) => `<div style="padding:5px 0;${i ? '' : 'font-weight:500'}">${t}${i ? '' : ` <span style="color:var(--acc)">•</span>`}</div>`).join('')}</div>
  <div class="cap" style="margin-top:28px">Mini-apps · synced</div>
  <div class="row" style="border-top:1px solid var(--hair);margin-top:10px">${fSteps(30)}<span style="flex:1;font-size:15.5px">Steps</span><span style="font-size:13px;color:var(--fg2)">6,843</span></div>
  <div class="row" style="color:var(--acc)">${icon('plus', 18, 2)}<span style="flex:1;font-size:15.5px">New mini-app</span></div>
  <div class="cap" style="margin-top:26px">Shortcuts</div><div style="font-size:14px;color:var(--fg3);margin-top:10px">None yet. Add one from Apps.</div>
  <div style="flex:1"></div>
  <div class="cap">Status</div>
  <div style="margin-top:10px;display:grid;grid-template-columns:1fr 1fr;gap:10px 14px;font-size:13px">${[['Executor', 'synced 20:38'], ['AI provider', 'connected'], ['Data access', '5 of 7'], ['Watch', 'connected']].map(([a, b]) => `<div><div style="display:flex;align-items:center;gap:6px;font-weight:600"><i class="dot"></i>${a}</div><div style="color:var(--fg2);margin:2px 0 0 13px">${b}</div></div>`).join('')}</div>
  <div style="font-size:12px;color:var(--fg3);margin-top:18px">Orbit 0.1.0 (1) · iPhone Duo</div></div>`;
  const body = `<div class="f" style="position:absolute;inset:0">${fWall(night)}${statusBar()}${fMenu('right:18px;top:58px')}
<div style="position:absolute;left:26px;top:112px"><div class="cap">Saturday, December 12</div><div class="thin" style="font-size:112px;margin-top:10px">20:41</div></div>
${fArc(night, 201, 610, fArcItems(54))}
<div style="position:absolute;left:18px;right:18px;bottom:112px;display:flex;gap:8px;overflow:hidden">${FSUG.map((t) => `<span style="flex:none;height:32px;padding:0 13px;border-radius:16px;display:flex;align-items:center;font-size:13.5px;background:color-mix(in srgb,var(--surf) 70%,transparent)">${t}</span>`).join('')}</div>
${fPrompt({ style: 'left:16px;right:16px;bottom:38px' })}
${drawer ? `<div style="position:absolute;inset:0;background:${night ? 'rgba(0,0,0,.45)' : 'rgba(20,15,40,.25)'}"></div>${side}` : ''}
${fHomebar}</div>`;
  return fPage(`${drawer ? 'drawer' : 'home'}-outer-f-${N(night)}`, night, 402, 874, body);
}

function fHomeInner(night) {
  const w = 1000, h = 704, rail = 76, right = w - 64, cx = rail + (right - rail) / 2;
  const railIc = (ic, on) => `<span style="width:44px;height:44px;border-radius:50%;display:flex;align-items:center;justify-content:center;${on ? 'background:var(--surf2);' : 'color:var(--fg2)'}">${icon(ic, 20)}</span>`;
  const body = `<div class="f" style="position:absolute;inset:0">${orbit(w, h, { night })}${duoColumn()}
<div class="solid" style="position:absolute;left:12px;top:12px;bottom:12px;width:${rail - 12}px;border-radius:32px;display:flex;flex-direction:column;align-items:center;padding:14px 0;gap:8px">
  ${logo(24)}<div style="height:10px"></div>${railIc('home', true)}${railIc('grid')}${fSteps(32)}${railIc('plus')}<span style="flex:1"></span>
  <span style="position:relative">${railIc('logs')}</span><span style="position:relative">${railIc('gear')}<i class="dot" style="position:absolute;right:8px;top:8px"></i></span></div>
<div style="position:absolute;left:${rail + 40}px;top:44px"><div class="cap">Saturday, December 12</div><div class="thin" style="font-size:120px;margin-top:10px">20:41</div></div>
${fArc(night, cx + 60, 420, fArcItems(52), { rx: 160 })}
${fPrompt({ style: `left:${cx - 260 + 60}px;width:520px;bottom:40px` })}
</div>`;
  return fPage(`home-inner-f-${N(night)}`, night, w, h, body);
}

function fWindow(night) {
  const g = night ? '#5BE39A' : '#1FA463';
  const body = `<div class="f" style="position:absolute;inset:0">${fWall(night)}<div style="position:absolute;inset:0;background:${night ? 'rgba(0,0,0,.35)' : 'rgba(20,15,40,.18)'}"></div>${statusBar()}
<div class="solid" style="position:absolute;left:10px;right:10px;top:60px;bottom:10px;border-radius:40px;padding:20px 22px;overflow:hidden">
  <div style="display:flex;align-items:center;gap:12px">${fSteps(40)}<div style="flex:1"><div style="font-size:20px;font-weight:600">Steps</div><div style="font-size:12.5px;color:var(--fg2)">Mini-app · synced 20:38</div></div>
  <span class="ci" style="width:38px;height:38px;background:var(--surf2);color:var(--acc)">${icon('sparkle', 17)}</span><span class="ci" style="width:38px;height:38px;background:var(--surf2);color:var(--fg)">${icon('close', 15, 2.2)}</span></div>
  <div class="cap" style="margin-top:44px">Today</div>
  <div class="thin" style="font-size:96px;margin-top:8px">6,843</div>
  <div style="font-size:17px;color:var(--fg2);margin-top:6px">of 10,000 steps · 68%</div>
  <div style="height:10px;border-radius:5px;background:var(--surf2);margin-top:26px;overflow:hidden"><i style="display:block;height:100%;width:68.4%;background:${g};border-radius:5px"></i></div>
  <div style="display:flex;justify-content:space-between;font-size:12.5px;color:var(--fg3);margin-top:8px"><span>0</span><span>Goal 10,000</span></div>
  <div style="margin-top:34px;border-top:1px solid var(--hair)">
  <div class="row"><span style="flex:1;font-size:15.5px">Still to go</span><span style="font-size:15.5px;font-weight:600">3,157</span></div>
  <div class="row"><span style="flex:1;font-size:15.5px">Widget and Watch</span><span style="color:var(--fg3)">${icon('chevron', 16)}</span></div></div>
</div>${fHomebar}</div>`;
  return fPage(`miniapp-steps-f-${N(night)}`, night, 402, 874, body);
}

function fPromptUse(night) {
  const ok = `<span class="dot" style="width:8px;height:8px"></span>`;
  const body = `<div class="f" style="position:absolute;inset:0">${fWall(night)}
<div class="solid" style="position:absolute;inset:0;box-shadow:none;background:color-mix(in srgb,var(--surf) 94%,transparent)"></div>${statusBar()}
<div style="position:absolute;left:22px;right:22px;top:66px;display:flex;align-items:center"><span class="cap">Orbit</span><span style="flex:1"></span>${icon('close', 18, 2)}</div>
<div style="position:absolute;left:22px;right:22px;top:110px">
  <div style="font-size:26px;font-weight:300;letter-spacing:-.02em;line-height:1.25">Show how I slept this week</div>
  <div style="font-size:15.5px;line-height:1.5;color:var(--fg2);margin-top:14px">You slept <b style="color:var(--fg)">7 h 05 min</b> on average. Friday was the shortest night. I’m building <b style="color:var(--fg)">Sleep</b> as a mini-app.</div>
  <div style="margin-top:22px;padding:18px;border-radius:26px;background:var(--surf2)">
    <div style="display:flex;align-items:center;gap:12px">${fSleep(40)}<div style="flex:1"><div style="font-size:17px;font-weight:600">Sleep</div><div style="font-size:12.5px;color:var(--acc);font-weight:600">Building · 3 of 4</div></div></div>
    <div style="margin-top:16px">${sleepPreview(night, { ht: 100, wd: 300 })}</div>
    <div style="margin-top:14px;font-size:13.5px;color:var(--fg2);display:flex;flex-direction:column;gap:7px">${['Manifest written · 5 components', 'Checked against the catalog', 'Health › Sleep allowed'].map((t) => `<div style="display:flex;align-items:center;gap:9px">${ok}${t}</div>`).join('')}<div style="display:flex;align-items:center;gap:9px;color:var(--fg)"><span class="dot" style="width:8px;height:8px;background:var(--acc)"></span>Adding to Apps…</div></div>
  </div>
  <div class="cap" style="margin-top:24px">Next</div>
  ${['Make it a Lock Screen widget', 'Set a sleep goal of 8 h', 'Compare with last week'].map((t) => `<div class="sug"><span style="color:var(--acc)">${icon('sparkle', 16)}</span><span style="flex:1">${t}</span><span style="color:var(--fg3)">${icon('chevron', 15)}</span></div>`).join('')}
</div>
${fPrompt({ style: 'left:16px;right:16px;bottom:38px', ph: 'Reply or change Sleep' })}
${fHomebar}</div>`;
  return fPage(`prompt-f-${N(night)}`, night, 402, 874, body);
}

function fPages() {
  const both = (fn) => [fn(false), fn(true)];
  const home = both((n) => fHomeOuter(n)), drawer = both((n) => fHomeOuter(n, true)), win = both(fWindow), pr = both(fPromptUse), inner = both(fHomeInner);
  const row = (i, t) => ({ title: t, h: 480, items: [[home, 'Home'], [drawer, 'Drawer: status, settings'], [win, 'Mini-app window'], [pr, 'Prompt: reply, build']].map(([p, l]) => ({ ...p[i], label: l })) });
  const sheet = overview('overview-f', 'Orbit · F Horizon (alternative)', 'Fresh take on the same brief: planet wallpaper, solid surfaces, thin type, apps on an orbit arc, prompt at the bottom.', [
    row(0, 'Outer display · light'), row(1, 'Outer display · night'),
    { title: 'Inner display (1000 × 704 pt)', h: 330, items: [{ ...inner[0], label: 'Home · light' }, { ...inner[1], label: 'Home · night' }] },
  ]);
  return [sheet, ...home, ...drawer, ...win, ...pr, ...inner];
}
const pages = process.env.ALL ? [...finalPages(), ...archivePages()] : finalPages();

function findChrome() {
  if (process.argv[2]) return process.argv[2];
  if (process.env.CHROME) return process.env.CHROME;
  const base = join(homedir(), '.cache/ms-playwright');
  if (existsSync(base)) {
    // Die Headless-Shell braucht weniger Systembibliotheken als das volle Chromium.
    for (const d of readdirSync(base).filter((d) => d.startsWith('chromium_headless_shell-')).sort().reverse()) {
      const p = join(base, d, 'chrome-headless-shell-linux64/chrome-headless-shell');
      if (existsSync(p)) return p;
    }
  }
  throw new Error('Kein Chrome gefunden: Pfad als Argument oder CHROME setzen.');
}
const chrome = findChrome();
for (const p of pages.filter((p) => !process.env.ONLY || p.name.includes(process.env.ONLY))) {
  const out = join(pngDir, `${p.name}.png`);
  const scale = p.name.startsWith('overview') ? 1.25 : 2; // 2× reicht für Mockups und hält das Repo schlank
  execFileSync(chrome, ['--no-sandbox', '--disable-gpu', '--hide-scrollbars', '--allow-file-access-from-files',
    `--force-device-scale-factor=${scale}`, `--window-size=${p.w},${p.h}`, '--virtual-time-budget=2000',
    `--screenshot=${out}`, `file://${join(here, p.name + '.html')}`], { stdio: 'ignore' });
  console.log(out);
}
