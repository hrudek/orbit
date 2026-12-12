// Erzeugt die Orbit-Mockups als eigenständige HTML-Dateien und rendert sie zu PNG.
// Aufruf: node docs/design/mockups/build.mjs [pfad/zu/chrome]
// Ohne Pfad wird CHROME oder Playwrights chrome-headless-shell im Cache genutzt.
import { writeFileSync, readdirSync, existsSync, mkdirSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { execFileSync } from 'node:child_process';
import { homedir } from 'node:os';

const here = dirname(fileURLToPath(import.meta.url));
const pngDir = join(here, 'png');
mkdirSync(pngDir, { recursive: true });

const tint = {
  dark: { green: '#4ADE9B', cyan: '#5CCBF5', indigo: '#9B9BFF', orange: '#FFB35C', pink: '#FF7FB8', red: '#FF7070', accent: '#B9A6FF' },
  light: { green: '#17A56A', cyan: '#1592CC', indigo: '#5B55D6', orange: '#E07A12', pink: '#D9457F', red: '#E04848', accent: '#6A4DF0' },
};

const P = {
  search: '<circle cx="11" cy="11" r="6.5"/><path d="M16 16l4.5 4.5"/>',
  sparkle: '<path d="M11 3.5l1.7 4.8 4.8 1.7-4.8 1.7L11 16.5l-1.7-4.8L4.5 10l4.8-1.7z"/><path d="M18.5 15l.6 1.6 1.6.6-1.6.6-.6 1.6-.6-1.6-1.6-.6 1.6-.6z"/>',
  mic: '<rect x="9" y="3" width="6" height="11" rx="3"/><path d="M5.5 11a6.5 6.5 0 0 0 13 0M12 17.5V21"/>',
  walk: '<circle cx="13.5" cy="4.2" r="1.7"/><path d="M9 21l2.6-6.4M14.8 21l-.6-4.4-2.6-2.4.9-5.2M7.5 12.5l1.2-3.4 3.9-1.6 2.6 3.4 3 1"/>',
  drop: '<path d="M12 3.2c3.2 4.1 6 7.4 6 10.8a6 6 0 0 1-12 0c0-3.4 2.8-6.7 6-10.8z"/>',
  moon: '<path d="M19.5 14.6A7.6 7.6 0 1 1 9.4 4.5a6 6 0 0 0 10.1 10.1z"/>',
  focus: '<circle cx="12" cy="12" r="8"/><circle cx="12" cy="12" r="4"/><circle cx="12" cy="12" r=".9" fill="currentColor"/>',
  list: '<path d="M4 6.5l1.4 1.4L8 5.3M4 12.5l1.4 1.4L8 11.3M4 18.5l1.4 1.4L8 17.3M11.5 6.5H20M11.5 12.5H20M11.5 18.5H20"/>',
  hourglass: '<path d="M7 3.5h10M7 20.5h10M8 3.5c0 5 8 4.6 8 8.5s-8 3.5-8 8.5M16 3.5c0 5-8 4.6-8 8.5s8 3.5 8 8.5"/>',
  plus: '<path d="M12 5v14M5 12h14"/>',
  grid: '<rect x="4" y="4" width="6.5" height="6.5" rx="2"/><rect x="13.5" y="4" width="6.5" height="6.5" rx="2"/><rect x="4" y="13.5" width="6.5" height="6.5" rx="2"/><rect x="13.5" y="13.5" width="6.5" height="6.5" rx="2"/>',
  back: '<path d="M14.5 5.5L8 12l6.5 6.5"/>',
  more: '<circle cx="6" cy="12" r="1.3" fill="currentColor"/><circle cx="12" cy="12" r="1.3" fill="currentColor"/><circle cx="18" cy="12" r="1.3" fill="currentColor"/>',
  home: '<path d="M4.5 11L12 4.5l7.5 6.5V19.5h-5v-5.5h-5v5.5h-5z"/>',
  phone: '<rect x="7" y="3" width="10" height="18" rx="2.6"/><path d="M10.5 18h3"/>',
  watch: '<rect x="6.5" y="6.5" width="11" height="11" rx="3.2"/><path d="M9 6.5l.6-3.5h4.8l.6 3.5M9 17.5l.6 3.5h4.8l.6-3.5"/>',
  up: '<path d="M12 19V5.5M6.5 11L12 5.5 17.5 11"/>',
  widget: '<rect x="4" y="4" width="16" height="7" rx="2.2"/><rect x="4" y="13.5" width="7" height="6.5" rx="2.2"/><rect x="13.5" y="13.5" width="6.5" height="6.5" rx="2.2"/>',
  draft: '<path d="M5 19l1-4L15.5 5.5l3 3L9 18z"/><path d="M13.5 7.5l3 3"/>',
  person: '<circle cx="12" cy="8.5" r="3.6"/><path d="M5 20c.8-3.6 3.6-5.5 7-5.5s6.2 1.9 7 5.5"/>',
  chevron: '<path d="M9.5 5.5L16 12l-6.5 6.5"/>',
  flash: '<path d="M9 3h6l-1 6h-4zM10 9h4v12h-4z"/>',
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

function wallpaper(mode, w, h, { limb = 0.7, sunX = 0.68, orbit = true, stars = true } = {}) {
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
  <circle cx="${cx}" cy="${cy}" r="${r}" fill="${rim}" opacity=".55" filter="url(#soft)"/>
  <circle cx="${cx}" cy="${cy}" r="${r}" fill="url(#planet)"/>
  <circle cx="${cx}" cy="${cy}" r="${r - 0.5}" fill="none" stroke="${rim}" stroke-width="1.4" opacity=".9"/>
  ${orbitFront}
</svg>`;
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
.crisp .only-crisp{display:initial}.crisp .only-soft{display:none}
.crisp .sec,.crisp .cap{font-family:"SF Mono","Liberation Mono",monospace;font-size:11.5px;font-weight:500;letter-spacing:.08em;text-transform:uppercase}
.crisp.dark{--glass:rgba(10,10,28,.36);--edge:rgba(255,255,255,.13);--hi:rgba(255,255,255,.1);--shade:0 1px 0 rgba(0,0,0,.2)}
.crisp.light{--glass:rgba(255,255,255,.5);--edge:rgba(28,24,54,.1);--hi:rgba(255,255,255,.8);--shade:0 1px 0 rgba(60,40,110,.06)}
.crisp .tile{border-radius:20px}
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
<html lang="de"><head><meta charset="utf-8"><title>Orbit – ${name}</title>
<style>:root{--w:${w}px;--h:${h}px;--accent:${t.accent}}${css}${extraCss}</style></head>
<body class="${mode}${crisp ? ' crisp' : ''}"><div class="screen">${body}</div></body></html>`;
  writeFileSync(join(here, `${name}.html`), html);
  return { name, w, h };
}

const T = (mode) => tint[mode];
function tiles(mode, x0, y0, colW, gap) {
  const t = T(mode);
  const full = colW * 2 + gap;
  return `
<div class="tile glass" style="--t:${t.green};left:${x0}px;top:${y0}px;width:${full}px;height:148px;display:flex;gap:16px;align-items:center"><span class="idx">01</span>
  <div style="position:relative;width:112px;height:112px;flex:none">${ring(112, 12, 0.684, t.green)}
    <div class="circle" style="position:absolute;inset:0;color:${t.green}">${icon('walk', 30, 2)}</div></div>
  <div style="flex:1;position:relative">
    <div class="head" style="color:var(--label2);font-size:14px">Schritte</div>
    <div class="val num" style="font-size:40px;margin-top:4px">6.843</div>
    <div class="sub">von 10.000 · Stand 20:38</div>
    <div class="bar" style="margin-top:12px"><i style="width:68.4%"></i></div>
  </div>
</div>
<div class="tile glass" style="--t:${t.cyan};left:${x0}px;top:${y0 + 160}px;width:${colW}px;height:124px"><span class="idx">02</span>
  <div class="head"><span class="badge" style="width:28px;height:28px">${icon('drop', 16, 2)}</span>Wasser</div>
  <div class="val num">5<small>/ 8 Gläser</small></div>
  <div class="bar" style="margin-top:14px"><i style="width:62%"></i></div>
</div>
<div class="tile glass" style="--t:${t.indigo};left:${x0 + colW + gap}px;top:${y0 + 160}px;width:${colW}px;height:124px"><span class="idx">03</span>
  <div class="head"><span class="badge" style="width:28px;height:28px">${icon('moon', 16, 2)}</span>Schlaf</div>
  <div class="val num">7:12<small>h</small></div>
  <div class="sub">Bettzeit 23:00</div>
</div>
<div class="tile glass" style="--t:${t.orange};left:${x0}px;top:${y0 + 296}px;width:${colW}px;height:124px"><span class="idx">04</span>
  <div class="head"><span class="badge" style="width:28px;height:28px">${icon('focus', 16, 2)}</span>Fokus</div>
  <div class="val num">2<small>von 4 Blöcken</small></div>
  <div style="display:flex;gap:5px;margin-top:14px">${[1, 1, 0, 0].map((on) => `<i style="flex:1;height:8px;border-radius:4px;background:${on ? t.orange : 'color-mix(in srgb,' + t.orange + ' 18%,transparent)'}"></i>`).join('')}</div>
</div>
<div class="tile glass" style="--t:${t.pink};left:${x0 + colW + gap}px;top:${y0 + 296}px;width:${colW}px;height:124px"><span class="idx">05</span>
  <div class="head"><span class="badge" style="width:28px;height:28px">${icon('list', 16, 2)}</span>Einkauf</div>
  <div class="val num">6<small>offen</small></div>
  <div class="sub">Hafermilch, Äpfel, Kaffee …</div>
</div>
<div class="tile glass" style="--t:${t.red};left:${x0}px;top:${y0 + 432}px;width:${colW}px;height:124px"><span class="idx">06</span>
  <div class="head"><span class="badge" style="width:28px;height:28px">${icon('hourglass', 16, 2)}</span>Weihnachten</div>
  <div class="val num">12<small>Tage</small></div>
</div>
<div class="tile" style="--t:${t.accent};left:${x0 + colW + gap}px;top:${y0 + 432}px;width:${colW}px;height:124px;border:1.5px dashed var(--label3);display:flex;flex-direction:column;align-items:center;justify-content:center;gap:8px;color:var(--label2);font-weight:600;font-size:15px">
  <span class="spark">${icon('sparkle', 26, 1.8)}</span>Neue Mini-App
</div>`;
}

function dayArc(mode, w, x, y) {
  const t = T(mode);
  const h = 34;
  const pt = (f) => { const a = Math.PI * (1 - f); return [w / 2 + Math.cos(a) * (w / 2), h - Math.sin(a) * h]; };
  const [nx, ny] = pt(0.86);
  const ev = [[0.33, t.orange], [0.45, t.orange], [0.6, t.green], [0.93, t.indigo]];
  return `<svg style="position:absolute;left:${x}px;top:${y}px;overflow:visible" width="${w}" height="${h + 4}">
<path d="M0 ${h} A ${w / 2} ${h} 0 0 1 ${w} ${h}" fill="none" stroke="var(--label3)" stroke-width="1" stroke-dasharray="1.5 4"/>
<path d="M0 ${h} A ${w / 2} ${h} 0 0 1 ${nx} ${ny}" fill="none" stroke="var(--label2)" stroke-width="1.4"/>
${ev.map(([f, c]) => { const [ex, ey] = pt(f); return `<circle cx="${ex}" cy="${ey}" r="3" fill="${c}"/>`; }).join('')}
<circle cx="${nx}" cy="${ny}" r="9" fill="var(--accent)" opacity=".3"/><circle cx="${nx}" cy="${ny}" r="4.5" fill="var(--label)"/>
</svg>`;
}

function homeOuter(mode, crisp = true) {
  const w = 402, h = 874;
  const body = `${wallpaper(mode, w, h, { limb: 0.34, sunX: 0.74 })}
${statusBar()}
<div style="position:absolute;left:24px;right:24px;top:66px;display:flex;justify-content:space-between;align-items:center">
  <span class="cap" style="display:flex;align-items:center;gap:7px;color:var(--label)">${logo(20)}<span style="font-size:15px">Orbit</span></span>
  <span class="glass circle" style="width:38px;height:38px">${icon('person', 18)}</span>
</div>
<div style="position:absolute;left:24px;top:116px">
  <div class="cap"><span class="only-soft">SAMSTAG, 12. DEZEMBER</span><span class="only-crisp">SA 12.12. · 20:41 · 7 MINI-APPS</span></div>
  <div style="font-size:36px;font-weight:700;letter-spacing:-.025em;margin-top:2px">Guten Abend</div>
  <div style="font-size:15px;color:var(--label2);margin-top:4px">Noch 3.157 Schritte bis zum Ziel.</div>
</div>
${dayArc(mode, w - 48, 24, 214)}
<div style="position:absolute;left:24px;right:24px;top:258px;display:flex;justify-content:space-between" ><span class="sec"><span class="only-crisp">01 / </span>Im Orbit</span><span class="cap">Bearbeiten</span></div>
${tiles(mode, 16, 284, 179, 12)}
<div style="position:absolute;left:0;right:0;bottom:0;height:190px;background:linear-gradient(transparent,${mode === 'dark' ? 'rgba(6,7,22,.92) 60%' : 'rgba(236,226,246,.9) 60%'})"></div>
<div style="position:absolute;left:16px;right:16px;bottom:32px;display:flex;gap:10px;align-items:center">
  <span class="glass circle" style="width:54px;height:54px;flex:none">${icon('grid', 22)}</span>
  <div class="glass field" style="height:54px;flex:1"><span class="spark">${icon('sparkle', 20)}</span><span class="ph">Frag Orbit …</span><span class="kbd" style="margin-right:2px">/</span><span class="circle" style="width:38px;height:38px;color:var(--label2)">${icon('mic', 19)}</span></div>
</div>
<div class="homebar"></div>`;
  return page(`home-outer-${mode}${crisp ? '' : '-soft'}`, w, h, mode, body, '', crisp);
}

function steps(mode) {
  const w = 402, h = 874, t = T(mode);
  const body = `<div style="position:absolute;inset:-40px;filter:blur(34px) saturate(130%)">${wallpaper(mode, w + 80, h + 80, { limb: 0.5, stars: false })}</div>
<div style="position:absolute;inset:0;background:radial-gradient(90% 55% at 50% 30%,color-mix(in srgb,${t.green} 28%,transparent),transparent 70%),${mode === 'dark' ? 'rgba(6,8,24,.45)' : 'rgba(255,255,255,.25)'}"></div>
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
<div class="glass" style="position:absolute;left:16px;right:16px;top:706px;border-radius:22px;padding:14px 16px;display:flex;gap:12px;align-items:center">
  <span class="badge" style="--t:${t.green};width:36px;height:36px">${icon('widget', 18, 1.8)}</span>
  <div style="flex:1"><div style="font-size:15px;font-weight:600">Als Widget &amp; auf der Watch</div><div style="font-size:13px;color:var(--label2)">Klein, Mittel, Sperrbildschirm, Komplikation</div></div>
  <span style="color:var(--label3)">${icon('chevron', 18)}</span>
</div>
<div class="glass" style="position:absolute;left:16px;right:16px;top:586px;height:106px;border-radius:22px;padding:12px 16px">
  <div style="display:flex;justify-content:space-between"><span class="sec" style="font-size:12px">Woche</span><span class="cap" style="font-size:11px">Ø 8.214</span></div>
  <div style="display:flex;gap:10px;align-items:flex-end;height:56px;margin-top:8px">${[[0.82, 'So'], [1.04, 'Mo'], [0.66, 'Di'], [0.91, 'Mi'], [1.12, 'Do'], [0.5, 'Fr'], [0.684, 'Sa']].map(([v, d], i) => `<div style="flex:1;display:flex;flex-direction:column;align-items:center;gap:4px"><i style="width:100%;height:${Math.min(v, 1.12) * 40}px;border-radius:5px;background:${i === 6 ? t.green : `color-mix(in srgb,${t.green} ${v >= 1 ? 55 : 28}%,transparent)`}"></i><span class="mono" style="font-size:10px;color:var(--label3)">${d}</span></div>`).join('')}</div>
</div>
<div style="position:absolute;left:16px;right:16px;bottom:32px;display:flex;gap:10px;align-items:center">
  <div class="glass field" style="height:54px;flex:1"><span class="spark">${icon('sparkle', 20)}</span><span class="ph">Schritte mit KI ändern …</span><span class="kbd" style="margin-right:8px">/</span></div>
</div>
<div class="homebar"></div>`;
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
  const body = `<div style="position:absolute;inset:-40px;filter:blur(24px)">${wallpaper(mode, w + 80, h + 80, { limb: 0.38, sunX: 0.74 })}</div>
<div style="position:absolute;inset:0;background:${mode === 'dark' ? 'rgba(5,6,20,.5)' : 'rgba(240,236,250,.35)'}"></div>
${statusBar()}
<div style="position:absolute;left:16px;right:16px;top:64px;display:flex;align-items:center;justify-content:space-between">
  <span class="cap" style="display:flex;gap:6px;align-items:center;color:var(--label)"><span class="spark">${icon('sparkle', 18)}</span>Orbit KI</span>
  <span class="cap">Abbrechen</span>
</div>
<div class="sec" style="position:absolute;left:24px;top:110px">Gefunden</div>
<div class="glass" style="position:absolute;left:16px;right:16px;top:134px;border-radius:20px;padding:12px 14px;display:flex;align-items:center;gap:12px">
  <span class="badge" style="--t:${t.red};width:34px;height:34px">${icon('hourglass', 18, 2)}</span>
  <div style="flex:1"><div style="font-size:16px;font-weight:600">Weihnachten</div><div style="font-size:13px;color:var(--label2)">Countdown · noch 12 Tage</div></div>
  <span style="color:var(--label3)">${icon('chevron', 18)}</span>
</div>
<div class="sec" style="position:absolute;left:24px;top:210px">Mit KI erstellen</div>
<div class="glass strong" style="position:absolute;left:16px;right:16px;top:234px;border-radius:26px;padding:14px;border:1px solid color-mix(in srgb,var(--accent) 55%,transparent)">
  <div style="display:flex;gap:14px;align-items:center">
    <div class="glass" style="--t:${t.red};width:96px;height:96px;border-radius:20px;position:relative;flex:none;display:flex;align-items:center;justify-content:center;overflow:hidden">
      ${ring(78, 8, 0.6, t.red, { glow: false })}
      <div style="position:absolute;inset:0;display:flex;flex-direction:column;align-items:center;justify-content:center"><span class="num" style="font-size:22px;font-weight:700">24</span><span style="font-size:11px;color:var(--label2)">Tage</span></div>
    </div>
    <div style="flex:1">
      <div style="font-size:12px;font-weight:600;color:var(--accent);letter-spacing:.04em">ENTWURF</div>
      <div style="font-size:18px;font-weight:700;margin-top:2px">Urlaub Lissabon</div>
      <div style="font-size:13px;color:var(--label2);margin-top:4px;line-height:1.35">Countdown bis 5. Januar, mit Widget und Komplikation.</div>
    </div>
  </div>
  <div style="display:flex;gap:6px;margin-top:12px;flex-wrap:nowrap">${['Nur Sperrbildschirm', 'Blau statt rot', 'Stunden zeigen'].map((c) => `<span class="glass" style="border-radius:999px;padding:5px 10px;font-size:12.5px;white-space:nowrap;box-shadow:none">${c}</span>`).join('')}</div>
  <div style="display:flex;gap:10px;margin-top:12px">
    <span class="glass" style="flex:1;border-radius:999px;height:44px;display:flex;align-items:center;justify-content:center;font-weight:600;box-shadow:none">Verwerfen</span>
    <span style="flex:1.4;border-radius:999px;height:44px;display:flex;align-items:center;justify-content:center;font-weight:600;background:var(--accent);color:var(--on-accent);gap:6px">${icon('plus', 18, 2.2)}Zu Orbit hinzufügen</span>
  </div>
</div>
<div class="only-crisp" style="position:absolute;left:16px;right:16px;top:468px"><div style="display:flex;gap:8px">${[['/neu', 'erstellen'], ['/widget', ''], ['/watch', '']].map(([k, d]) => `<span class="kbd" style="height:28px">${k}${d ? `<span style="color:var(--label3);margin-left:6px">${d}</span>` : ''}</span>`).join('')}</div></div>
<div style="position:absolute;left:16px;right:16px;bottom:310px;display:flex;gap:10px;align-items:center">
  <div class="glass field" style="height:54px;flex:1;border-color:color-mix(in srgb,var(--accent) 60%,transparent)"><span class="spark">${icon('sparkle', 20)}</span>
  <span style="flex:1;white-space:nowrap;overflow:hidden">Countdown bis zum Urlaub<span class="caret"></span></span>
  <span class="circle" style="width:38px;height:38px;background:var(--accent);color:var(--on-accent)">${icon('up', 20, 2.2)}</span></div>
</div>
${kb}
<div class="homebar"></div>`;
  return page(`command-ai-${mode}`, w, h, mode, body, css);
}

function inner(mode) {
  const w = 832, h = 720, t = T(mode);
  const side = 252;
  const item = (ic, label, { sel = false, tc, right = '' } = {}) => `<div style="display:flex;align-items:center;gap:10px;height:38px;padding:0 10px;border-radius:12px;font-size:15px;${sel ? 'background:var(--glass-strong);font-weight:600;box-shadow:inset 0 0 0 1px var(--edge)' : ''}">
${tc ? `<span class="badge" style="--t:${tc};width:24px;height:24px">${icon(ic, 14, 2)}</span>` : `<span style="color:var(--label2);display:flex">${icon(ic, 19)}</span>`}<span style="flex:1">${label}</span>${right}</div>`;
  const dockIcon = (ic, tc) => `<span class="badge" style="--t:${tc};width:46px;height:46px">${icon(ic, 22, 2)}</span>`;
  const mx = side + 16, mw = w - mx;
  const colW = 160, gap = 12, gx = mx + (mw - (colW * 3 + gap * 2)) / 2;
  const tile = (x, y, tc, ic, name, val, unit, extra = '') => `<div class="tile glass" style="--t:${tc};left:${x}px;top:${y}px;width:${colW}px;height:112px">
<div class="head" style="font-size:14px"><span class="badge" style="width:26px;height:26px">${icon(ic, 15, 2)}</span>${name}</div>
<div class="val num" style="font-size:28px">${val}<small>${unit}</small></div>${extra}</div>`;
  const body = `${wallpaper(mode, w, h, { limb: 0.6, sunX: 0.7 })}
${statusBar()}
<div class="glass strong" style="position:absolute;left:10px;top:48px;bottom:10px;width:${side}px;border-radius:28px;padding:14px 12px;display:flex;flex-direction:column;gap:2px">
  <div style="display:flex;align-items:center;gap:8px;padding:2px 8px 12px;font-size:19px;font-weight:700">${logo(24)}Orbit</div>
  <div class="glass" style="height:38px;border-radius:12px;display:flex;align-items:center;gap:8px;padding:0 10px;color:var(--label2);font-size:15px;margin-bottom:8px;box-shadow:none">${icon('search', 17)}Suchen</div>
  ${item('home', 'Start', { sel: true })}
  ${item('grid', 'Alle Mini-Apps', { right: '<span style="color:var(--label3);font-size:13px">7</span>' })}
  ${item('draft', 'KI-Entwürfe', { right: '<span style="color:var(--label3);font-size:13px">1</span>' })}
  <div class="sec" style="font-size:12px;padding:16px 10px 6px"><span class="only-crisp">01 / </span>Angepinnt</div>
  ${item('walk', 'Schritte', { tc: t.green })}
  ${item('drop', 'Wasser', { tc: t.cyan })}
  ${item('moon', 'Schlaf', { tc: t.indigo })}
  ${item('focus', 'Fokus', { tc: t.orange })}
  <div style="flex:1"></div>
  <div class="sec" style="font-size:12px;padding:6px 10px"><span class="only-crisp">02 / </span>Geräte</div>
  ${item('phone', 'iPhone Duo', { right: '<span style="font-size:12px;color:var(--label3)">dieses</span>' })}
  ${item('watch', 'Apple Watch', { right: `<i style="width:8px;height:8px;border-radius:50%;background:${t.green}"></i>` })}
</div>
<div style="position:absolute;left:${mx}px;width:${mw}px;top:78px;text-align:center">
  <div class="num" style="font-size:86px;font-weight:700;letter-spacing:-.045em;line-height:1">20:41</div>
  <div style="font-size:17px;font-weight:600;color:var(--label2);margin-top:8px">Samstag, 12. Dezember · noch 3.157 Schritte</div>
</div>
<div class="glass field" style="position:absolute;left:${mx + (mw - 420) / 2}px;width:420px;top:226px;height:52px"><span class="spark">${icon('sparkle', 20)}</span><span class="ph">Frag Orbit oder erstelle eine Mini-App</span><span class="kbd" style="margin-right:8px">/</span></div>
${tile(gx, 312, t.green, 'walk', 'Schritte', '6.843', '/ 10.000', '<div class="bar" style="margin-top:12px"><i style="width:68%"></i></div>')}
${tile(gx + colW + gap, 312, t.cyan, 'drop', 'Wasser', '5', '/ 8', '<div class="bar" style="margin-top:12px"><i style="width:62%"></i></div>')}
${tile(gx + (colW + gap) * 2, 312, t.indigo, 'moon', 'Schlaf', '7:12', 'h', '<div class="sub">Bettzeit 23:00</div>')}
${tile(gx, 436, t.orange, 'focus', 'Fokus', '2', 'von 4', '<div class="sub">nächster Block 9:00</div>')}
${tile(gx + colW + gap, 436, t.pink, 'list', 'Einkauf', '6', 'offen', '<div class="sub">Hafermilch, Äpfel …</div>')}
${tile(gx + (colW + gap) * 2, 436, t.red, 'hourglass', 'Weihnachten', '12', 'Tage')}
<div class="glass" style="position:absolute;left:${mx + (mw - 392) / 2}px;width:392px;top:600px;height:70px;border-radius:26px;display:flex;align-items:center;justify-content:center;gap:12px">
  ${dockIcon('walk', t.green)}${dockIcon('drop', t.cyan)}${dockIcon('moon', t.indigo)}${dockIcon('focus', t.orange)}
  <i style="width:1px;height:34px;background:var(--edge)"></i>
  <span class="glass circle" style="width:46px;height:46px;box-shadow:none;border-radius:14px">${icon('grid', 22)}</span>
  <span class="circle" style="width:46px;height:46px;border-radius:14px;background:var(--accent);color:var(--on-accent)">${icon('sparkle', 22)}</span>
</div>`;
  return page(`home-inner-${mode}`, w, h, mode, body);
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
<div style="position:absolute;left:208px;top:70px;width:170px;height:170px;border-radius:26px;padding:16px;${wbg(t.red)}">
  <span class="badge" style="--t:${t.red};width:30px;height:30px">${icon('hourglass', 17, 2)}</span>
  <div class="num" style="font-size:48px;font-weight:700;margin-top:14px;line-height:1">12</div>
  <div style="font-size:15px;font-weight:600;margin-top:4px">Tage</div>
  <div style="font-size:12px;color:var(--label2)">bis Weihnachten</div>
</div>
<div style="position:absolute;left:24px;top:246px;width:170px;text-align:center;font-size:11.5px;color:var(--label2)">Orbit · Schritte</div>
<div style="position:absolute;left:208px;top:246px;width:170px;text-align:center;font-size:11.5px;color:var(--label2)">Orbit · Weihnachten</div>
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
  <div style="position:relative;width:72px;height:72px;border-radius:50%;background:rgba(255,255,255,.14);-webkit-backdrop-filter:blur(16px);backdrop-filter:blur(16px);display:flex;flex-direction:column;align-items:center;justify-content:center">
    ${icon('hourglass', 16, 2.2)}<span class="num" style="font-size:20px;font-weight:700;line-height:1.1">12</span><span style="font-size:10px">Tage</span>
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
<div style="position:absolute;right:16px;top:14px;font-size:14px;font-weight:600;color:${t.red}" class="num">12 T</div>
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

function directions() {
  const w = 900, h = 1000, s = 0.82;
  const soft = homeOuter('dark', false), crisp = homeOuter('dark', true);
  const frame = (x, file, label, sub) => `<div style="position:absolute;left:${x}px;top:110px;width:${402 * s}px;height:${874 * s}px;border-radius:${44 * s}px;overflow:hidden;box-shadow:0 20px 50px rgba(30,20,60,.35)">
<iframe src="${file}.html" width="402" height="874" style="border:0;transform:scale(${s});transform-origin:0 0"></iframe></div>
<div style="position:absolute;left:${x}px;width:${402 * s}px;top:${110 + 874 * s + 20}px"><div style="font-size:19px;font-weight:700">${label}</div><div style="font-size:14px;color:var(--label2);margin-top:5px;line-height:1.45">${sub}</div></div>`;
  const body = `<div style="position:absolute;inset:0;background:#ECE9F4"></div>
<div style="position:absolute;left:0;right:0;top:34px;text-align:center"><div style="font-size:24px;font-weight:800">Orbit · zwei Richtungen</div><div style="font-size:15px;color:var(--label2);margin-top:4px">Gleicher Inhalt und Aufbau, andere Haltung</div></div>
${frame(90, soft.name, 'A · Dämmerung', 'Weich und atmosphärisch: runde Glasflächen, Tönungs-Schimmer, Text ohne Mono. Am nächsten an der Stimmung des Executor-Screens.')}
${frame(480, crisp.name, 'B · Horizont-Konsole (empfohlen)', 'Gleiche Atmosphäre, aber knapp und befehlsorientiert: Mono-Labels, Nummerierung, Haarlinien, Slash-Befehle. Anleihen beim Stil von Anomaly/opencode.')}`;
  return page('directions', w, h, 'light', body, '', false);
}

const pages = [
  directions(),
  homeOuter('dark'), homeOuter('light'),
  steps('dark'),
  command('dark'),
  inner('light'), inner('dark'),
  widgets('dark'),
  lock('dark'),
  watch(),
];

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
for (const p of pages) {
  const out = join(pngDir, `${p.name}.png`);
  const scale = p.w > 800 ? 2 : 3;
  execFileSync(chrome, ['--no-sandbox', '--disable-gpu', '--hide-scrollbars', '--allow-file-access-from-files',
    `--force-device-scale-factor=${scale}`, `--window-size=${p.w},${p.h}`, '--virtual-time-budget=2000',
    `--screenshot=${out}`, `file://${join(here, p.name + '.html')}`], { stdio: 'ignore' });
  console.log(out);
}
