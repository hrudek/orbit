let uid = 0;
const f = (n) => n.toFixed(1);

function rng(seed) {
  let s = seed % 2147483647;
  if (s <= 0) s += 2147483646;
  return () => (s = (s * 16807) % 2147483647) / 2147483647;
}

function ridge(r, w, y, amp, rough = 0.55, levels = 7) {
  let pts = [y + (r() - 0.5) * amp, y + (r() - 0.5) * amp];
  let a = amp;
  for (let l = 0; l < levels; l++) {
    const n = [];
    for (let i = 0; i < pts.length - 1; i++) n.push(pts[i], (pts[i] + pts[i + 1]) / 2 + (r() - 0.5) * a);
    n.push(pts[pts.length - 1]);
    pts = n;
    a *= rough;
  }
  return pts.map((py, i) => [(i * w) / (pts.length - 1), py]);
}

function smooth(pts) {
  let d = `M${f(pts[0][0])} ${f(pts[0][1])}`;
  for (let i = 0; i < pts.length - 1; i++) {
    const p0 = pts[i - 1] || pts[i], p1 = pts[i], p2 = pts[i + 1], p3 = pts[i + 2] || p2;
    d += ` C${f(p1[0] + (p2[0] - p0[0]) / 6)} ${f(p1[1] + (p2[1] - p0[1]) / 6)} ${f(p2[0] - (p3[0] - p1[0]) / 6)} ${f(p2[1] - (p3[1] - p1[1]) / 6)} ${f(p2[0])} ${f(p2[1])}`;
  }
  return d;
}

const fillTo = (pts, w, y) => `M0 ${f(y)} ` + pts.map(([x, py]) => `L${f(x)} ${f(py)}`).join(' ') + ` L${f(w)} ${f(y)} Z`;
const lin = (id, stops, x2 = 0, y2 = 1) =>
  `<linearGradient id="${id}" x1="0" y1="0" x2="${x2}" y2="${y2}">${stops.map(([o, c, a = 1]) => `<stop offset="${o}" stop-color="${c}" stop-opacity="${a}"/>`).join('')}</linearGradient>`;

const hx = (c) => [1, 3, 5].map((i) => parseInt(c.slice(i, i + 2), 16));
const mix = (a, b, t) => '#' + hx(a).map((v, i) => Math.round(v + (hx(b)[i] - v) * t).toString(16).padStart(2, '0')).join('');

function pine(x, y, ht) {
  const wd = ht * 0.4, tiers = 6, step = ht / tiers;
  let l = '';
  for (let j = 1; j <= tiers; j++) {
    const yy = y - ht + step * j, ww = wd * (j / tiers) * 0.5 + wd * 0.06;
    l += ` L${f(x - ww * 0.42)} ${f(yy - step * 0.18)} L${f(x - ww)} ${f(yy)}`;
  }
  return `M${f(x)} ${f(y - ht)}${l} L${f(x - wd * 0.08)} ${f(y)} L${f(x + wd * 0.08)} ${f(y)}${mirror(x, y, ht, wd, tiers, step)} Z`;
}
function mirror(x, y, ht, wd, tiers, step) {
  let s = '';
  for (let j = tiers; j >= 1; j--) {
    const yy = y - ht + step * j, ww = wd * (j / tiers) * 0.5 + wd * 0.06;
    s += ` L${f(x + ww)} ${f(yy)} L${f(x + ww * 0.42)} ${f(yy - step * 0.18)}`;
  }
  return s;
}

function peaks(r, w, base, amp, count) {
  const pk = Array.from({ length: count }, () => ({ x: r() * w * 1.2 - w * 0.1, hgt: amp * (0.35 + r() * 0.65), wd: w * (0.05 + r() * 0.12), sk: 0.7 + r() * 0.6 }));
  const det = ridge(r, w, 0, amp * 0.5, 0.62, 8);
  const pts = [];
  for (let i = 0; i < det.length; i++) {
    const x = det[i][0];
    let m = amp * 0.08;
    for (const q of pk) {
      const dx = x - q.x, k = dx < 0 ? q.wd : q.wd * q.sk;
      m = Math.max(m, q.hgt * (1 - Math.abs(dx) / k));
    }
    pts.push([x, base - m + det[i][1] * (0.25 + 0.75 * m / amp)]);
  }
  return pts;
}

function bank(r, x0, y0, x1, y1, h, color, scale, w) {
  let trees = '', edge = [];
  const n = 60;
  for (let i = 0; i <= n; i++) {
    const t = i / n, e = t * t;
    edge.push([x0 + (x1 - x0) * t, y0 + (y1 - y0) * e]);
  }
  const fill = `M${f(x0)} ${f(h + 20)} ` + edge.map(([x, y]) => `L${f(x)} ${f(y)}`).join(' ') + ` L${f(x1 < x0 ? w + 20 : -20)} ${f(h + 20)} L${f(x0)} ${f(h + 20)} Z`;
  for (let i = 0; i <= n; i++) {
    const t = i / n, [ex, ey] = edge[i];
    const cnt = 2 + Math.floor(t * 3);
    for (let k = 0; k < cnt; k++) {
      const ht = h * scale * (0.035 + 0.2 * t * t) * (0.65 + r() * 0.6);
      const dx = (r() - 0.5) * 30 * (0.3 + t);
      const dy = r() * ht * 0.35;
      trees += pine(ex + dx, ey + dy + 2, ht) + ' ';
    }
  }
  return `<path d="${fill}" fill="${color}"/><path d="${trees}" fill="${color}"/>`;
}

export function bergsee(w, h, { night = false, hy, sunX = 0.64, sunH = 0.56, ampScale = 1 } = {}) {
  const p = `bs${uid++}`, r = rng(41), S = hy, sunY = hy - S * sunH;
  const C = night
    ? { sky: [[0, '#0A1130'], [0.45, '#1C2652'], [0.8, '#3E3F74'], [1, '#6C6290']], sun: '#E4E9FF', sunR: 0.022, glow: '#8E9AE0', glowA: 0.35,
        far: '#5A5A8C', near: '#1B2047', mist: '#7E7DB0', mistA: 0.45, lake: [[0, '#5B5688'], [0.3, '#2B2F5E'], [1, '#0B0F2A']],
        pine: '#060918', back: '#121838', shore: '#151B3E', spark: '#DCE3FF', rays: 0, vig: '#000000', vigA: 0.45 }
    : { sky: [[0, '#A6ACD6'], [0.35, '#C6BCDD'], [0.72, '#EACDD2'], [1, '#F8DCC4']], sun: '#FFF8E8', sunR: 0.05, glow: '#FFE2BC', glowA: 0.9,
        far: '#D5C2D9', near: '#6A5F93', mist: '#F7E2D8', mistA: 0.6, lake: [[0, '#F4D9CB'], [0.22, '#D2BBD2'], [1, '#776EA2']],
        pine: '#332E5A', back: '#5C5488', shore: '#5D5587', spark: '#FFF6E4', rays: 1, vig: '#4A3E78', vigA: 0.28 };
  const N = 7;
  let mtn = '', defs = '';
  for (let i = 0; i < N; i++) {
    const t = i / (N - 1);
    const base = hy - S * (0.2 - 0.19 * t) * ampScale, amp = S * (0.36 - 0.24 * t) * ampScale;
    const pts = peaks(r, w, base, amp, Math.round(w / 90) + 3);
    const blur = (1 - t) * 1.4;
    defs += `<filter id="${p}f${i}" x="-5%" y="-20%" width="110%" height="140%"><feGaussianBlur stdDeviation="${f(blur)}"/></filter>`;
    mtn += `<path d="${fillTo(pts, w, hy + 1)}" fill="${mix(C.far, C.near, Math.pow(t, 1.15))}"${blur > 0.2 ? ` filter="url(#${p}f${i})"` : ''}/>`;
    if (i === 2 && C.rays) mtn += `<g filter="url(#${p}ray)" opacity=".9">${Array.from({ length: 9 }, (_, k) => {
      const x = w * (sunX - 0.35 + k * 0.085 + (r() - 0.5) * 0.03), wd = w * (0.012 + r() * 0.02);
      return `<path d="M${f(sunX * w)} ${f(sunY)} L${f(x)} ${f(hy)} L${f(x + wd)} ${f(hy)} Z" fill="${C.sun}" opacity="${f(0.07 + r() * 0.08)}"/>`;
    }).join('')}</g>`;
    if (i < N - 1) mtn += `<rect x="0" y="${f(base - S * 0.1)}" width="${w}" height="${f(hy - base + S * 0.1)}" fill="url(#${p}m)" opacity="${f(C.mistA * (1 - t * 0.6))}"/>`;
  }
  const shoreTrees = Array.from({ length: Math.round(w / 3) }, (_, i) => pine(i * 3 + r() * 2, hy + 1, 3 + r() * 6 * (0.5 + Math.abs(i * 3 / w - sunX))) ).join(' ');
  const L = h - hy;
  let spark = '';
  for (let i = 0; i < 110; i++) {
    const q = Math.pow(r(), 1.25), y = hy + 2 + q * L * 0.9, spread = 8 + q * w * 0.16;
    const len = 3 + r() * (10 + q * 30);
    spark += `<rect x="${f(sunX * w + (r() - 0.5) * 2 * spread - len / 2)}" y="${f(y)}" width="${f(len)}" height="${f(0.7 + q * 1.4)}" rx=".6" fill="${C.spark}" opacity="${f((night ? 0.18 : 0.35) + r() * 0.45 * (1 - q * 0.6))}"/>`;
  }
  let ripples = '';
  for (let i = 0; i < 40; i++) {
    const q = Math.pow(r(), 1.4), y = hy + 3 + q * L, len = 20 + r() * w * 0.25;
    ripples += `<rect x="${f(r() * w - len / 2)}" y="${f(y)}" width="${f(len)}" height="${f(0.6 + q)}" fill="${C.spark}" opacity="${f(0.05 + r() * 0.08)}"/>`;
  }
  const stars = night ? Array.from({ length: 36 }, () => `<circle cx="${f(r() * w)}" cy="${f(r() * S * 0.45)}" r="${f(0.4 + r() * 0.7)}" fill="#fff" opacity="${f(0.25 + r() * 0.45)}"/>`).join('') : '';
  const sr = Math.min(w, h) * C.sunR;
  const scene = `<rect width="${w}" height="${f(hy + 1)}" fill="url(#${p}s)"/>
${stars}
<circle cx="${f(sunX * w)}" cy="${f(sunY)}" r="${f(Math.max(w, h) * 0.55)}" fill="url(#${p}g)"/>
<circle cx="${f(sunX * w)}" cy="${f(sunY)}" r="${f(sr)}" fill="${C.sun}" opacity=".95" filter="url(#${p}sb)"/>
<g filter="url(#${p}haze)" opacity="${night ? 0.1 : 0.55}"><ellipse cx="${f(w * 0.25)}" cy="${f(S * 0.32)}" rx="${f(w * 0.4)}" ry="${f(S * 0.025)}" fill="#fff"/><ellipse cx="${f(w * 0.8)}" cy="${f(S * 0.22)}" rx="${f(w * 0.35)}" ry="${f(S * 0.02)}" fill="#fff"/></g>
${mtn}`;
  return `<svg class="wall" width="${w}" height="${h}" viewBox="0 0 ${w} ${h}" style="position:absolute;inset:0">
<defs>${lin(`${p}s`, C.sky)}${lin(`${p}l`, C.lake)}
${lin(`${p}m`, [[0, C.mist, 0], [0.7, C.mist, 0.85], [1, C.mist, 0.95]])}
<radialGradient id="${p}g" cx=".5" cy=".5" r=".5"><stop offset="0" stop-color="${C.glow}" stop-opacity="${C.glowA}"/><stop offset=".12" stop-color="${C.glow}" stop-opacity="${f(C.glowA * 0.45)}"/><stop offset=".45" stop-color="${C.glow}" stop-opacity="${f(C.glowA * 0.12)}"/><stop offset="1" stop-color="${C.glow}" stop-opacity="0"/></radialGradient>
<filter id="${p}sb" x="-100%" y="-100%" width="300%" height="300%"><feGaussianBlur stdDeviation="${f(sr * 0.25)}"/></filter>
<filter id="${p}ray" x="-20%" y="-20%" width="140%" height="140%"><feGaussianBlur stdDeviation="5"/></filter>
<filter id="${p}haze" x="-20%" y="-100%" width="140%" height="300%"><feGaussianBlur stdDeviation="${f(S * 0.02)}"/></filter>
<filter id="${p}rb" x="0" y="0" width="100%" height="100%"><feGaussianBlur stdDeviation="0.8 3"/></filter>
<filter id="${p}n" x="0" y="0" width="100%" height="100%"><feTurbulence type="fractalNoise" baseFrequency=".85" numOctaves="2" seed="9" stitchTiles="stitch"/><feColorMatrix type="saturate" values="0"/></filter>
<radialGradient id="${p}v" cx=".5" cy=".45" r=".8"><stop offset=".6" stop-color="${C.vig}" stop-opacity="0"/><stop offset="1" stop-color="${C.vig}" stop-opacity="${C.vigA}"/></radialGradient>
<clipPath id="${p}c"><rect x="0" y="${f(hy)}" width="${w}" height="${f(L)}"/></clipPath>${defs}</defs>
${scene}
<rect x="0" y="${f(hy)}" width="${w}" height="${f(L)}" fill="url(#${p}l)"/>
<g clip-path="url(#${p}c)"><g transform="translate(0 ${f(2 * hy)}) scale(1 -1)" opacity="${night ? 0.4 : 0.5}" filter="url(#${p}rb)">${scene}</g></g>
<ellipse cx="${f(sunX * w)}" cy="${f(hy + L * 0.35)}" rx="${f(w * 0.07)}" ry="${f(L * 0.4)}" fill="${C.glow}" opacity="${night ? 0.12 : 0.35}" filter="url(#${p}haze)"/>
${ripples}${spark}
<path d="${shoreTrees}" fill="${C.shore}" opacity=".85"/>
${bank(r, -10, hy + L * 0.04, w * 0.3, h + 10, h, C.back, 0.7, w)}
${bank(r, w + 10, hy - S * 0.02, w * 0.74, h + 10, h, C.back, 0.7, w)}
${bank(r, -10, hy + L * 0.3, w * 0.2, h + 30, h, C.pine, 0.95, w)}
${bank(r, w + 10, hy + L * 0.18, w * 0.84, h + 30, h, C.pine, 0.95, w)}
<rect width="${w}" height="${h}" fill="url(#${p}v)"/>
<rect width="${w}" height="${h}" filter="url(#${p}n)" opacity=".12" style="mix-blend-mode:overlay"/>
</svg>`;
}

function frame(p, w, h, { vig = '#000000', vigA = 0.3, grainA = 0.1 } = {}) {
  return {
    defs: `<filter id="${p}n" x="0" y="0" width="100%" height="100%"><feTurbulence type="fractalNoise" baseFrequency=".85" numOctaves="2" seed="9" stitchTiles="stitch"/><feColorMatrix type="saturate" values="0"/></filter>
<radialGradient id="${p}v" cx=".5" cy=".45" r=".8"><stop offset=".6" stop-color="${vig}" stop-opacity="0"/><stop offset="1" stop-color="${vig}" stop-opacity="${vigA}"/></radialGradient>`,
    top: `<rect width="${w}" height="${h}" fill="url(#${p}v)"/><rect width="${w}" height="${h}" filter="url(#${p}n)" opacity="${grainA}" style="mix-blend-mode:overlay"/>`,
  };
}
const svg = (w, h, defs, body) => `<svg class="wall" width="${w}" height="${h}" viewBox="0 0 ${w} ${h}" style="position:absolute;inset:0"><defs>${defs}</defs>${body}</svg>`;
const blurF = (id, sd, pad = 100) => `<filter id="${id}" x="-${pad}%" y="-${pad}%" width="${100 + 2 * pad}%" height="${100 + 2 * pad}%"><feGaussianBlur stdDeviation="${f(sd)}"/></filter>`;
function starField(r, w, hMax, n, big = 6) {
  let s = '';
  for (let i = 0; i < n; i++) s += `<circle cx="${f(r() * w)}" cy="${f(Math.pow(r(), 1.3) * hMax)}" r="${f(0.3 + r() * 0.6)}" fill="#fff" opacity="${f(0.2 + r() * 0.55)}"/>`;
  for (let i = 0; i < big; i++) { const x = r() * w, y = r() * hMax * 0.8; s += `<circle cx="${f(x)}" cy="${f(y)}" r="3" fill="#fff" opacity=".12"/><circle cx="${f(x)}" cy="${f(y)}" r="1.1" fill="#fff" opacity=".9"/>`; }
  return s;
}

export function orbit(w, h, { night = false } = {}) {
  const p = `or${uid++}`, r = rng(7);
  const R = Math.min(w * 0.36, h * 0.22), cx = w * 0.5, cy = h * 0.74, tilt = -16;
  const C = night
    ? { sky: [[0, '#02030A'], [0.55, '#080A1C'], [0.85, '#15163A'], [1, '#262556']], glow: '#5F6CE0', glowA: 0.4,
        pl: [[0, '#3A3B78'], [0.45, '#15173A'], [1, '#04050E']], rim: '#AFC0FF', ring: '#FFFFFF', ringA: 1, moon: ['#FFFFFF', '#9AA3D8'], vig: '#000000', vigA: 0.5 }
    : { sky: [[0, '#BFC6E6'], [0.45, '#DCD6EE'], [0.8, '#F3E2E6'], [1, '#FBE9DC']], glow: '#FFFFFF', glowA: 0.85,
        pl: [[0, '#D9D4F4'], [0.5, '#9E97D2'], [1, '#5C5796']], rim: '#FFFFFF', ring: '#FFFFFF', ringA: 1, moon: ['#FFFFFF', '#C9C3EA'], vig: '#4A3E78', vigA: 0.22 };
  const fr = frame(p, w, h, { vig: C.vig, vigA: C.vigA, grainA: night ? 0.12 : 0.1 });
  const bands = [[1.3, 0.5, 1.2], [1.38, 0.28, 6], [1.48, 0.95, 2.2], [1.56, 0.45, 4], [1.7, 0.18, 12], [1.85, 0.55, 1]];
  const ring = (night ? '' : bands.map(([k, a, sw]) => `<ellipse cx="${f(cx)}" cy="${f(cy + 1)}" rx="${f(R * k)}" ry="${f(R * k * 0.26)}" fill="none" stroke="#5C5796" stroke-opacity="${f(a * 0.25)}" stroke-width="${sw + 1}"/>`).join('')) + bands.map(([k, a, sw]) => `<ellipse cx="${f(cx)}" cy="${f(cy)}" rx="${f(R * k)}" ry="${f(R * k * 0.26)}" fill="none" stroke="${C.ring}" stroke-opacity="${f(a * C.ringA)}" stroke-width="${sw}"/>`).join('');
  const mx = w * 0.82, my = h * 0.56, mr = Math.max(4, R * 0.045);
  const defs = `${lin(`${p}s`, C.sky)}
<radialGradient id="${p}pl" cx=".68" cy=".12" r="1"><stop offset="0" stop-color="${C.pl[0][1]}"/><stop offset="${C.pl[1][0]}" stop-color="${C.pl[1][1]}"/><stop offset="1" stop-color="${C.pl[2][1]}"/></radialGradient>
<radialGradient id="${p}g" cx=".5" cy=".5" r=".5"><stop offset="0" stop-color="${C.glow}" stop-opacity="${C.glowA}"/><stop offset=".5" stop-color="${C.glow}" stop-opacity="${f(C.glowA * 0.25)}"/><stop offset="1" stop-color="${C.glow}" stop-opacity="0"/></radialGradient>
<radialGradient id="${p}m" cx=".35" cy=".3" r=".8"><stop offset="0" stop-color="${C.moon[0]}"/><stop offset="1" stop-color="${C.moon[1]}"/></radialGradient>
<clipPath id="${p}b"><rect x="${f(cx - 3 * w)}" y="${f(cy - 3 * h)}" width="${6 * w}" height="${3 * h}" transform="rotate(${tilt} ${f(cx)} ${f(cy)})"/></clipPath>
<clipPath id="${p}f"><rect x="${f(cx - 3 * w)}" y="${f(cy)}" width="${6 * w}" height="${3 * h}" transform="rotate(${tilt} ${f(cx)} ${f(cy)})"/></clipPath>
<clipPath id="${p}pc"><circle cx="${f(cx)}" cy="${f(cy)}" r="${f(R)}"/></clipPath>
${blurF(`${p}b1`, R * 0.08)}${blurF(`${p}b2`, 2)}${blurF(`${p}b3`, w * 0.06)}${fr.defs}`;
  const rings = (clip) => `<g clip-path="url(#${p}${clip})"><g transform="rotate(${tilt} ${f(cx)} ${f(cy)})">${ring}</g></g>`;
  const body = `<rect width="${w}" height="${h}" fill="url(#${p}s)"/>
${night ? starField(r, w, h * 0.62, Math.round(w * h / 2200)) : `<g filter="url(#${p}b3)" opacity=".6"><ellipse cx="${f(w * 0.2)}" cy="${f(h * 0.2)}" rx="${f(w * 0.5)}" ry="${f(h * 0.03)}" fill="#fff"/><ellipse cx="${f(w * 0.85)}" cy="${f(h * 0.33)}" rx="${f(w * 0.4)}" ry="${f(h * 0.025)}" fill="#fff"/></g>`}
<circle cx="${f(cx)}" cy="${f(cy)}" r="${f(R * 1.9)}" fill="url(#${p}g)"/>
${rings('b')}
<circle cx="${f(cx)}" cy="${f(cy)}" r="${f(R * 1.015)}" fill="${C.rim}" opacity="${night ? 0.5 : 0.8}" filter="url(#${p}b1)"/>
<circle cx="${f(cx)}" cy="${f(cy)}" r="${f(R)}" fill="url(#${p}pl)"/>
<g clip-path="url(#${p}pc)" opacity="${night ? 0.12 : 0.16}">${Array.from({ length: 7 }, (_, i) => `<ellipse cx="${f(cx)}" cy="${f(cy - R * (0.75 - i * 0.2))}" rx="${f(R * 1.2)}" ry="${f(R * 0.05)}" fill="${night ? '#8E9BFF' : '#FFFFFF'}" opacity="${f(0.15 + r() * 0.3)}" transform="rotate(${tilt} ${f(cx)} ${f(cy)})" filter="url(#${p}b2)"/>`).join('')}</g>
<g clip-path="url(#${p}pc)"><ellipse cx="${f(cx)}" cy="${f(cy + R * 0.06)}" rx="${f(R * 1.55)}" ry="${f(R * 0.3)}" fill="#000" opacity="${night ? 0.35 : 0.12}" transform="rotate(${tilt} ${f(cx)} ${f(cy)})" filter="url(#${p}b1)"/></g>
<circle cx="${f(cx)}" cy="${f(cy)}" r="${f(R - 0.6)}" fill="none" stroke="${C.rim}" stroke-width="1.4" opacity="${night ? 0.7 : 0.9}"/>
${rings('f')}
<circle cx="${f(mx)}" cy="${f(my)}" r="${f(mr * 4)}" fill="url(#${p}g)" opacity=".7"/>
<circle cx="${f(mx)}" cy="${f(my)}" r="${f(mr)}" fill="url(#${p}m)"/>
${fr.top}`;
  return svg(w, h, defs, body);
}

export function dunes(w, h, { night = false } = {}) {
  const p = `du${uid++}`, r = rng(23), hy = h * 0.58;
  const C = night
    ? { sky: [[0, '#060A1C'], [0.5, '#121B44'], [0.85, '#2A3366'], [1, '#43457A']], sun: '#EEF0FF', sunR: 0.018, glow: '#8D97D8', glowA: 0.4,
        lit: ['#4A4F86', '#3B4076', '#2E3264', '#232651', '#191B3F'], shade: ['#2E3262', '#23274F', '#1A1D40', '#121432', '#0B0C22'], line: '#9AA3E0', vig: '#000000', vigA: 0.45 }
    : { sky: [[0, '#D9D2E8'], [0.4, '#F1DACF'], [0.78, '#FAD0AE'], [1, '#F7C095']], sun: '#FFF6E2', sunR: 0.045, glow: '#FFD6A0', glowA: 0.95,
        lit: ['#F2CDB0', '#EDB892', '#E3A076', '#D3875C', '#BC6E45'], shade: ['#DDB3A4', '#CE9780', '#BD7D64', '#A3654B', '#854D36'], line: '#FFF1DE', vig: '#5A3A40', vigA: 0.25 };
  const fr = frame(p, w, h, { vig: C.vig, vigA: C.vigA, grainA: 0.11 });
  const sx = w * 0.7, sy = hy - h * 0.045, N = 5;
  let layers = '';
  for (let i = 0; i < N; i++) {
    const t = i / (N - 1);
    const base = hy + (h - hy) * (0.04 + 0.66 * Math.pow(t, 1.2)), A = h * (0.014 + 0.03 * t);
    const k1 = (0.55 + r() * 0.45) / w, k2 = (1.3 + r() * 0.8) / w, ph1 = r() * 6.3, ph2 = r() * 6.3;
    const yAt = (x) => base - A * 2 * (0.7 * Math.pow(0.5 + 0.5 * Math.sin(x * k1 * 6.28 + ph1), 1.8) + 0.3 * Math.pow(0.5 + 0.5 * Math.sin(x * k2 * 6.28 + ph2), 1.5));
    const pts = []; for (let x = -10; x <= w + 10; x += 5) pts.push([x, yAt(x)]);
    layers += `<path d="${smooth(pts)} L${w + 10} ${h + 10} L-10 ${h + 10} Z" fill="url(#${p}l${i})"/>`;
    const lee = pts.map(([x, y]) => [x - w * 0.05, y + A * 0.9]);
    layers += `<path d="${smooth(pts)} L${f(w + 10)} ${f(lee[lee.length - 1][1])} ${lee.slice().reverse().map(([x, y]) => `L${f(x)} ${f(y)}`).join(' ')} Z" fill="${C.shade[i]}" opacity=".55" filter="url(#${p}sb)"/>`;
    layers += `<path d="${smooth(pts)}" fill="none" stroke="${C.line}" stroke-width="${f(0.6 + t * 0.8)}" opacity="${night ? 0.28 : 0.5}"/>`;
    if (i >= N - 2) for (let k = 1; k < 14; k++) {
      const off = k * (5 + t * 6), amp = 0.5 + r() * 0.6;
      const rp = pts.filter((_, q) => q % 2 === 0).map(([x, y]) => [x, y + off + Math.sin(x * 0.05 + k) * 2 * amp]);
      layers += `<path d="${smooth(rp)}" fill="none" stroke="${C.line}" stroke-width=".7" opacity="${f((night ? 0.07 : 0.14) * (1 - k / 16))}"/>`;
    }
  }
  const defs = `${lin(`${p}s`, C.sky)}
${C.lit.map((c, i) => lin(`${p}l${i}`, [[0, c], [1, C.shade[i]]])).join('')}
<radialGradient id="${p}g" cx=".5" cy=".5" r=".5"><stop offset="0" stop-color="${C.glow}" stop-opacity="${C.glowA}"/><stop offset=".15" stop-color="${C.glow}" stop-opacity="${f(C.glowA * 0.45)}"/><stop offset=".5" stop-color="${C.glow}" stop-opacity="${f(C.glowA * 0.1)}"/><stop offset="1" stop-color="${C.glow}" stop-opacity="0"/></radialGradient>
${blurF(`${p}sb`, 3, 20)}${blurF(`${p}hz`, h * 0.02)}${blurF(`${p}su`, Math.min(w, h) * C.sunR * 0.25)}${fr.defs}`;
  const body = `<rect width="${w}" height="${h}" fill="url(#${p}s)"/>
${night ? starField(r, w, hy * 0.8, Math.round(w * h / 3000), 4) : ''}
<circle cx="${f(sx)}" cy="${f(sy)}" r="${f(Math.max(w, h) * 0.55)}" fill="url(#${p}g)"/>
<circle cx="${f(sx)}" cy="${f(sy)}" r="${f(Math.min(w, h) * C.sunR)}" fill="${C.sun}" filter="url(#${p}su)"/>
<g filter="url(#${p}hz)" opacity="${night ? 0.12 : 0.5}"><ellipse cx="${f(w * 0.3)}" cy="${f(hy * 0.55)}" rx="${f(w * 0.45)}" ry="${f(h * 0.018)}" fill="#fff"/><ellipse cx="${f(w * 0.75)}" cy="${f(hy * 0.75)}" rx="${f(w * 0.4)}" ry="${f(h * 0.014)}" fill="#fff"/></g>
${layers}${fr.top}`;
  return svg(w, h, defs, body);
}

export function coast(w, h, { night = false } = {}) {
  const p = `co${uid++}`, r = rng(57), hy = h * 0.62;
  const C = night
    ? { sky: [[0, '#060B20'], [0.55, '#14204A'], [0.9, '#34406E'], [1, '#4F5582']], sun: '#EEF2FF', sunR: 0.02, glow: '#8EA2E0', glowA: 0.38,
        sea: [[0, '#45507E'], [0.25, '#1E2A58'], [1, '#050A20']], far: '#3A4472', near: '#0D1230', cap: '#141A3C', foam: '#C9D3FF', spark: '#DCE3FF', vig: '#000000', vigA: 0.5 }
    : { sky: [[0, '#B4C4E4'], [0.45, '#D6D6EC'], [0.8, '#F4DCD6'], [1, '#FBE4CF']], sun: '#FFF7E6', sunR: 0.045, glow: '#FFE3BE', glowA: 0.9,
        sea: [[0, '#F0D9CF'], [0.18, '#A9BCD6'], [0.6, '#5F86AE'], [1, '#2F5378']], far: '#A6A6CB', near: '#3B3A66', cap: '#4D5A72', foam: '#FFFFFF', spark: '#FFF6E4', vig: '#2E3E6A', vigA: 0.25 };
  const fr = frame(p, w, h, { vig: C.vig, vigA: C.vigA, grainA: 0.1 });
  const sx = w * 0.62, sy = hy - h * 0.08, L = h - hy;
  const far = ridge(r, w * 0.5, 0, h * 0.02, 0.5, 6).map(([x, y]) => [w * 0.5 + x, hy - h * 0.035 * Math.sin(Math.PI * Math.min(1, x / (w * 0.5) * 1.2)) + y * 0.4]);
  const top = ridge(r, w * 0.4, 0, h * 0.025, 0.62, 6).map(([x, y]) => [x, hy - h * 0.1 + Math.pow(x / (w * 0.4), 2) * h * 0.035 + y]);
  const ex = w * 0.4, ey = top[top.length - 1][1];
  const wall = [[ex, ey], [ex + w * 0.025, ey + h * 0.015], [ex + w * 0.04, ey + h * 0.035], [ex + w * 0.07, ey + h * 0.05], [ex + w * 0.085, hy - h * 0.005], [ex + w * 0.13, hy + L * 0.12], [ex + w * 0.2, hy + L * 0.3], [ex + w * 0.26, h + 10]];
  const cliff = `M-10 ${f(top[0][1])} ${top.map(([x, y]) => `L${f(x)} ${f(y)}`).join(' ')} ${wall.map(([x, y]) => `L${f(x)} ${f(y)}`).join(' ')} L-10 ${h + 10} Z`;
  const midTop = ridge(r, w * 0.62, 0, h * 0.02, 0.6, 6).map(([x, y]) => [x, hy - h * 0.06 + Math.pow(x / (w * 0.62), 1.6) * h * 0.05 + y]);
  const mid = `M-10 ${f(midTop[0][1])} ${midTop.map(([x, y]) => `L${f(x)} ${f(y)}`).join(' ')} L${f(w * 0.66)} ${f(hy + 2)} L-10 ${f(hy + 2)} Z`;
  const stacks = [[0.56, 0.012, 0.03], [0.6, 0.008, 0.018]].map(([x, wd, ht]) => `<path d="M${f(w * x)} ${f(hy + 2)} L${f(w * x + w * wd * 0.2)} ${f(hy - h * ht)} L${f(w * x + w * wd)} ${f(hy - h * ht * 0.8)} L${f(w * x + w * wd * 1.3)} ${f(hy + 2)} Z" fill="${C.far}"/>`).join('');
  let waves = '', spark = '';
  for (let i = 0; i < 70; i++) { const q = Math.pow(r(), 1.6), y = hy + 2 + q * L, len = 10 + r() * w * (0.05 + q * 0.3); waves += `<rect x="${f(w * 0.3 + r() * w * 0.75 - len / 2)}" y="${f(y)}" width="${f(len)}" height="${f(0.5 + q * 1.2)}" fill="${C.spark}" opacity="${f(0.05 + r() * 0.12)}"/>`; }
  for (let i = 0; i < 120; i++) { const q = Math.pow(r(), 1.2), y = hy + 2 + q * L * 0.9, spread = 6 + q * w * 0.14, len = 3 + r() * (8 + q * 26); spark += `<rect x="${f(sx + (r() - 0.5) * 2 * spread - len / 2)}" y="${f(y)}" width="${f(len)}" height="${f(0.7 + q * 1.3)}" rx=".6" fill="${C.spark}" opacity="${f((night ? 0.2 : 0.4) + r() * 0.4 * (1 - q * 0.6))}"/>`; }
  const foam = Array.from({ length: 5 }, (_, i) => { const y = hy + 1 + i * 2.2, x = ex + w * 0.085 + i * 4; return `<path d="M${f(x)} ${f(y)} q${f(w * 0.06)} -1.5 ${f(w * (0.14 + r() * 0.08))} 0" fill="none" stroke="${C.foam}" stroke-width="1" opacity="${f(0.12 + r() * 0.12)}" stroke-linecap="round"/>`; }).join('');
  const defs = `${lin(`${p}s`, C.sky)}${lin(`${p}w`, C.sea)}
${lin(`${p}c`, [[0, C.cap], [0.25, C.near], [1, C.near]])}
${lin(`${p}cl`, [[0, '#ffffff', 0], [0.8, '#ffffff', 0], [1, '#ffffff', night ? 0.06 : 0.14]], 1, 0)}
<radialGradient id="${p}g" cx=".5" cy=".5" r=".5"><stop offset="0" stop-color="${C.glow}" stop-opacity="${C.glowA}"/><stop offset=".15" stop-color="${C.glow}" stop-opacity="${f(C.glowA * 0.4)}"/><stop offset=".5" stop-color="${C.glow}" stop-opacity="${f(C.glowA * 0.1)}"/><stop offset="1" stop-color="${C.glow}" stop-opacity="0"/></radialGradient>
<clipPath id="${p}cc"><path d="${cliff}"/></clipPath>${blurF(`${p}hz`, h * 0.02)}${blurF(`${p}fb`, 1.4, 20)}${blurF(`${p}su`, Math.min(w, h) * C.sunR * 0.25)}${blurF(`${p}fa`, 1, 10)}${fr.defs}`;
  const body = `<rect width="${w}" height="${f(hy + 1)}" fill="url(#${p}s)"/>
${night ? starField(r, w, hy * 0.75, Math.round(w * h / 3200), 4) : ''}
<circle cx="${f(sx)}" cy="${f(sy)}" r="${f(Math.max(w, h) * 0.55)}" fill="url(#${p}g)"/>
<circle cx="${f(sx)}" cy="${f(sy)}" r="${f(Math.min(w, h) * C.sunR)}" fill="${C.sun}" filter="url(#${p}su)"/>
<g filter="url(#${p}hz)" opacity="${night ? 0.12 : 0.55}"><ellipse cx="${f(w * 0.25)}" cy="${f(hy * 0.4)}" rx="${f(w * 0.45)}" ry="${f(h * 0.016)}" fill="#fff"/><ellipse cx="${f(w * 0.8)}" cy="${f(hy * 0.62)}" rx="${f(w * 0.4)}" ry="${f(h * 0.013)}" fill="#fff"/></g>
<rect x="0" y="${f(hy)}" width="${w}" height="${f(L)}" fill="url(#${p}w)"/>
<path d="${fillTo(far, w, hy + 1).replace('M0', `M${f(w * 0.5)}`)}" fill="${C.far}" filter="url(#${p}fa)"/>${stacks}
<rect x="0" y="${f(hy - 1)}" width="${w}" height="3" fill="${C.foam}" opacity="${night ? 0.08 : 0.25}" filter="url(#${p}fa)"/>
${waves}${spark}
<path d="${mid}" fill="${mix(C.far, C.near, 0.45)}" filter="url(#${p}fa)"/>
<path d="${cliff}" fill="url(#${p}c)"/><path d="${cliff}" fill="url(#${p}cl)"/>
<g filter="url(#${p}fb)">${foam}</g>
${fr.top}`;
  return svg(w, h, defs, body);
}

export function aurora(w, h, { night = false } = {}) {
  const p = `au${uid++}`, r = rng(88), m = Math.max(w, h);
  const fr = frame(p, w, h, { vig: night ? '#000000' : '#5A4A86', vigA: night ? 0.45 : 0.16, grainA: night ? 0.12 : 0.09 });
  if (!night) {
    const blobs = [['#FFB08A', 0.05, 0.62, 0.5], ['#A996FF', 0.95, 0.5, 0.55], ['#8FDCC4', 0.2, 0.95, 0.5], ['#86AEFF', 0.9, 0.92, 0.5], ['#FF9EC0', 0.55, 0.74, 0.4], ['#FFD9A8', 0.45, 0.4, 0.42], ['#C9C2FF', 0.2, 0.18, 0.4]];
    const defs = `${lin(`${p}s`, [[0, '#E4E3F4'], [0.5, '#F4EEF2'], [1, '#F6EAE6']])}${blurF(`${p}b`, m * 0.09)}${blurF(`${p}r`, 6, 20)}${fr.defs}`;
    const ribbon = (y0, a, sw) => `<path d="M${f(-w * 0.1)} ${f(h * y0)} C${f(w * 0.3)} ${f(h * (y0 - 0.12))} ${f(w * 0.6)} ${f(h * (y0 + 0.1))} ${f(w * 1.1)} ${f(h * (y0 - 0.05))}" fill="none" stroke="#fff" stroke-width="${sw}" opacity="${a}" filter="url(#${p}r)"/>`;
    const body = `<rect width="${w}" height="${h}" fill="url(#${p}s)"/>
<g filter="url(#${p}b)" opacity=".95">${blobs.map(([c, x, y, s]) => `<ellipse cx="${f(w * x)}" cy="${f(h * y)}" rx="${f(m * s * 0.55)}" ry="${f(m * s * 0.4)}" fill="${c}" opacity=".9"/>`).join('')}</g>
${ribbon(0.7, 0.45, m * 0.02)}${ribbon(0.78, 0.25, m * 0.05)}${ribbon(0.64, 0.3, m * 0.006)}
${fr.top}`;
    return svg(w, h, defs, body);
  }
  const hy = h * 0.8;
  const curtain = (y0, amp, col, n, seed) => {
    const q = rng(seed);
    let s = '';
    for (let i = 0; i < n; i++) {
      const x = (i / n) * w * 1.2 - w * 0.1, y = h * y0 + Math.sin(x / w * 6.28 * 0.55 + seed) * h * amp + Math.sin(x / w * 9 + seed) * h * 0.012;
      const len = h * (0.1 + 0.12 * (0.5 + 0.5 * Math.sin(x / w * 7 + seed)) + q() * 0.05);
      s += `<rect x="${f(x)}" y="${f(y - len)}" width="${f(w / n * 1.6)}" height="${f(len)}" fill="url(#${p}${col})" opacity="${f(0.18 + q() * 0.3)}"/>`;
    }
    return s;
  };
  const defs = `${lin(`${p}s`, [[0, '#02040E'], [0.55, '#06102A'], [0.85, '#0D2140'], [1, '#12304A']])}
${lin(`${p}g`, [[0, '#4BE3A6', 0], [0.6, '#4BE3A6', 0.55], [1, '#9BFFD6', 0.95]])}
${lin(`${p}t`, [[0, '#7A6BFF', 0], [0.5, '#7A6BFF', 0.45], [1, '#5CD6E8', 0.85]])}
${lin(`${p}h`, [[0, '#0A1428'], [1, '#03060F']])}
<filter id="${p}b1" x="-30%" y="-30%" width="160%" height="160%"><feGaussianBlur stdDeviation="3 1.5"/></filter>${blurF(`${p}b2`, m * 0.035)}${fr.defs}`;
  const sky = `${curtain(0.62, 0.05, 't', 160, 3)}${curtain(0.58, 0.07, 'g', 200, 11)}${curtain(0.7, 0.04, 'g', 140, 19)}`;
  const hill = ridge(r, w, hy, h * 0.05, 0.5, 8).map(([x, y]) => [x, y + Math.sin(x / w * 3.1) * h * 0.015]);
  const body = `<rect width="${w}" height="${h}" fill="url(#${p}s)"/>
${starField(r, w, h * 0.75, Math.round(w * h / 2400))}
<g filter="url(#${p}b2)" opacity=".7">${sky}</g>
<g filter="url(#${p}b1)">${sky}</g>
<rect x="0" y="${f(hy - h * 0.06)}" width="${w}" height="${f(h * 0.1)}" fill="#3FC79A" opacity=".08" filter="url(#${p}b2)"/>
<path d="${fillTo(hill, w, h + 5)}" fill="url(#${p}h)"/>
${fr.top}`;
  return svg(w, h, defs, body);
}

const linear = (c) => hx(c).map((v) => (v / 255) ** 2.2);

/** A BMP data URI from `shade(x, y, out)`, which writes the pixel's linear RGB. `grain` is in 8-bit steps. */
function bitmap(W, H, grain, shade) {
  const row = Math.ceil((W * 3) / 4) * 4, data = Buffer.alloc(54 + row * H), r = rng(29), out = [0, 0, 0];
  data.write('BM');
  data.writeUInt32LE(data.length, 2);
  data.writeUInt32LE(54, 10);
  data.writeUInt32LE(40, 14);
  data.writeInt32LE(W, 18);
  data.writeInt32LE(-H, 22);
  data.writeUInt16LE(1, 26);
  data.writeUInt16LE(24, 28);
  for (let y = 0; y < H; y++) {
    for (let x = 0; x < W; x++) {
      shade(x, y, out);
      const n = (r() + r() - 1) * grain, o = 54 + y * row + x * 3;
      for (let c = 0; c < 3; c++) data[o + 2 - c] = Math.max(0, Math.min(255, Math.round(255 * out[c] ** (1 / 2.2) + n)));
    }
  }
  return `data:image/bmp;base64,${data.toString('base64')}`;
}

/** Shaded per pixel: Chromium's 8-bit SVG blurs show bands in the dark blues. */
export function horizon(w, h, { night = false, scale } = {}) {
  const W = w * scale, H = h * scale, m = Math.min(W, H * 0.7), wide = w > h;
  // A ribbon hangs from its lit edge `a` (heights at five steps from the left to the right side) and fades over `depth`.
  const ribbons = (wide
    ? [{ a: [0.33, 0.44, 0.62, 0.9, 0.74], depth: [0.22, 0.24, 0.16, 0.08, 0.07] },
       { a: [0.6, 0.58, 0.74, 0.93, 0.8], depth: [0.3, 0.28, 0.2, 0.1, 0.09] },
       { a: [0.98, 0.84, 0.86, 0.98, 0.87], depth: [0.2, 0.24, 0.24, 0.18, 0.16] }]
    : [{ a: [0.36, 0.42, 0.6, 0.78, 0.72], depth: [0.24, 0.28, 0.2, 0.12, 0.1] },
       { a: [0.53, 0.585, 0.7, 0.88, 0.8], depth: [0.32, 0.32, 0.26, 0.14, 0.11] },
       { a: [0.77, 0.77, 0.85, 0.97, 0.89], depth: [0.28, 0.3, 0.28, 0.24, 0.2] }]
  ).map((k, i) => ({ ...k, ...[
    { body: ['#12A5FF', '#1450FF', '#5B22F0'], rim: ['#7DF1FF', '#58C4FF', '#A78CFF'], hot: 0.3 },
    { body: ['#4A22F2', '#1440FF', '#0BA6F5'], rim: ['#A88CFF', '#6FC0FF', '#8FF6FF'], hot: 0.62 },
    { body: ['#0B58F0', '#4A1FE0', '#8A24E0'], rim: ['#62D2FF', '#8C8CFF', '#D09BFF'], hot: 0.42 },
  ][i] }));
  const pastel = [['#58C4FF', '#6A98FF', '#A78CFF'], ['#9A86FF', '#6394FF', '#52CDF5'], ['#5CAAFF', '#8E88FF', '#C48AF8']];

  const bezier = (v, t) => {
    let q = v;
    while (q.length > 1) q = q.slice(1).map((n, i) => q[i] + (n - q[i]) * t);
    return q[0];
  };
  const blend = (stops, t) => [0, 1, 2].map((c) => bezier(stops.map((stop) => stop[c]), t));
  const columns = ribbons.map((k, i) => {
    const body = (night ? k.body : pastel[i]).map(linear), rim = k.rim.map(linear);
    return Array.from({ length: W }, (_, x) => {
      const t = x / (W - 1), y = H * bezier(k.a, t), slope = (H * (bezier(k.a, t + 1e-3) - bezier(k.a, t - 1e-3))) / (2e-3 * W);
      return { y, cos: 1 / Math.hypot(1, slope), depth: H * bezier(k.depth, t), body: blend(body, t), rim: blend(rim, t),
        power: 0.45 + 0.75 * Math.exp(-(((t - k.hot) / 0.38) ** 2)), fold: 0.34 + 0.16 * Math.sin(t * 4 + i * 2) };
    });
  });
  const sky = (night ? ['#0A1A3E', '#050B24', '#01020A'] : ['#DDECFC', '#EDF2FE', '#D6E2FB']).map(linear);
  const pools = (night
    ? [['#4B1BB5', 1, 0.48, 0.42, 0.2, 0.42], ['#0A3FA8', 0, 0.34, 0.5, 0.22, 0.16]]
    : [['#CDB8FF', 0.98, 0.48, 0.6, 0.26, 0.7], ['#FFFFFF', 0.4, 0.26, 0.6, 0.2, 0.5]]
  ).map(([c, ...rest]) => [linear(c), ...rest]);

  const href = bitmap(W, H, night ? 3.2 : 2.4, (x, y, out) => {
    const px = x / W, py = y / H, s = blend(sky, py);
    for (const [c, cx, cy, rx, ry, a] of pools) {
      const g = a * Math.exp(-(((px - cx) / rx) ** 2) - ((py - cy) / ry) ** 2);
      for (let j = 0; j < 3; j++) s[j] += night ? c[j] * g : (c[j] - s[j]) * g;
    }
    for (const column of columns) {
      const k = column[x], d = (y - k.y) * k.cos, u = d / m;
      if (u < -0.6) continue;
      const inside = Math.max(0, Math.min(1, d / scale + 0.5));
      const q = Math.max(0, d) / (k.depth * k.cos);
      const fall = Math.exp(-2.1 * q * q - 0.7 * q), fold = Math.exp(-(((q - k.fold) / 0.1) ** 2)) * (q < k.fold ? 1 : 0.8);
      const line = Math.exp(-Math.abs(u) / 0.0032), sheen = Math.exp(-Math.abs(u) / 0.022), halo = Math.exp(-Math.abs(u) / 0.075);
      for (let j = 0; j < 3; j++) {
        if (night) {
          s[j] = s[j] * (1 - 0.8 * inside * Math.exp(-0.5 * q))
            + k.power * (inside * (k.body[j] * (1.15 * fall + 0.2 * fold) + k.rim[j] * (1.9 * line + 0.48 * sheen)) + (1 - inside) * k.body[j] * 0.13 * halo);
        } else {
          s[j] += (1 - s[j]) * inside * 0.55 * Math.exp(-1.5 * q);
          s[j] += (k.body[j] - s[j]) * inside * Math.min(1, 0.6 + 0.4 * k.power) * (0.95 * fall + 0.05 * fold) * (1 - 0.35 * sheen);
          s[j] += (1 - s[j]) * (inside * (0.95 * line + 0.25 * sheen) + (1 - inside) * 0.4 * halo);
        }
      }
    }
    for (let j = 0; j < 3; j++) out[j] = night ? 1 - Math.exp(-1.35 * s[j]) : s[j];
  });
  return svg(w, h, '', `<image width="${w}" height="${h}" href="${href}"/>`);
}

function crest(r, points) {
  let pts = points, a = 0.13;
  for (let l = 0; l < 6; l++) {
    pts = pts.flatMap((q, i) => {
      const n = pts[i + 1];
      if (!n) return [q];
      return [q, [(q[0] + n[0]) / 2 + (r() - 0.5) * a * (n[0] - q[0]), (q[1] + n[1]) / 2 + (r() - 0.5) * 2 * a * (n[0] - q[0])]];
    });
    a *= 0.93;
  }
  return pts;
}

export function dusk(w, h, { night = false } = {}) {
  const p = `du${uid++}`, r = rng(173), wide = w > h, m = Math.max(w, h);
  const fr = frame(p, w, h, { vig: night ? '#120A2E' : '#7A6A9C', vigA: night ? 0.4 : 0.14, grainA: night ? 0.2 : 0.14 });
  const C = night
    ? { sky: [[0, '#241C4C'], [0.14, '#40296A'], [0.28, '#74387C'], [0.4, '#B9527C'], [0.5, '#E67A68'], [0.6, '#F7AE72']],
        sun: '#FFE9CF', glow: '#FFB673', glowA: 0.6, haze: '#F08F78', far: '#C2607C', mid: '#66357A', near: '#140C32' }
    : { sky: [[0, '#BCD2F0'], [0.2, '#D3DCF4'], [0.36, '#EBDDEE'], [0.5, '#FCE0D8'], [0.6, '#FFEBD0']],
        sun: '#FFFDF4', glow: '#FFF1D2', glowA: 0.95, haze: '#FFEFE4', far: '#E2C6DA', mid: '#A9A0D0', near: '#6C74B0' };
  // Crests from far to near as [x, height]. The outer display shows a part of the same range.
  const range = [
    [[-0.1, 0.5], [0.09, 0.8], [0.2, 0.42], [0.27, 0.5], [0.385, 0], [0.5, 0.45], [0.6, 1], [0.72, 0.4], [0.79, 0.55], [0.92, 0.15], [1.1, 0.7]],
    [[-0.1, 0.1], [0.05, 0.35], [0.22, 0.9], [0.31, 0.5], [0.44, 0.15], [0.55, 0.4], [0.68, 0.1], [0.84, 1], [0.95, 0.5], [1.1, 0.6]],
    [[-0.1, 0.9], [0.02, 0.75], [0.15, 0.2], [0.29, 0], [0.42, 0.55], [0.51, 0.95], [0.6, 0.5], [0.74, 0.1], [0.9, 0.35], [1.1, 0.9]],
    [[-0.1, 0], [0.08, 0.45], [0.19, 0.95], [0.3, 0.4], [0.43, 0.05], [0.58, 0.3], [0.71, 0.85], [0.8, 0.5], [0.95, 0], [1.1, 0.2]],
    [[-0.1, 1], [0.03, 0.7], [0.17, 0.15], [0.33, 0.1], [0.5, 0.6], [0.62, 0.3], [0.78, 0], [0.93, 0.8], [1.1, 1]],
    [[-0.1, 0.3], [0.1, 0.05], [0.25, 0.75], [0.36, 0.3], [0.52, 0], [0.68, 0.2], [0.82, 0.55], [1.1, 0]],
  ];
  const from = wide ? 0 : 0.2, span = wide ? 1 : 0.5, N = range.length;
  const sx = (w * (0.375 - from)) / span, sr = m * 0.042, sy = h * 0.515;
  let defs = lin(`${p}s`, C.sky), layers = '';
  range.forEach((points, i) => {
    const t = i / (N - 1), base = h * (0.57 + 0.4 * t), amp = m * (wide ? 0.105 : 0.1) * (0.85 + 0.3 * t);
    const pts = crest(r, points.map(([x, y]) => [(w * (x - from)) / span, base - amp * y]));
    const color = t < 0.5 ? mix(C.far, C.mid, t * 2) : mix(C.mid, C.near, t * 2 - 1);
    const left = pts[0][0], right = pts.at(-1)[0];
    defs += `<linearGradient id="${p}l${i}" gradientUnits="userSpaceOnUse" x1="0" y1="${f(base - amp)}" x2="0" y2="${f(base + h * 0.1)}"><stop offset="0" stop-color="${color}"/><stop offset="1" stop-color="${mix(color, C.haze, 0.62 * (1 - t) ** 1.2)}"/></linearGradient>`;
    defs += blurF(`${p}f${i}`, 0.8 * (1 - t) + 0.3, 5);
    layers += `<path d="M${f(left)} ${h + 10} ${pts.map(([x, y]) => `L${f(x)} ${f(y)}`).join(' ')} L${f(right)} ${h + 10} Z" fill="url(#${p}l${i})" filter="url(#${p}f${i})"/>`;
  });
  defs += `<radialGradient id="${p}g">${[[0, 1], [0.12, 0.72], [0.3, 0.36], [0.55, 0.11], [0.8, 0.02], [1, 0]].map(([o, a]) => `<stop offset="${o}" stop-color="${C.glow}" stop-opacity="${(C.glowA * a).toFixed(3)}"/>`).join('')}</radialGradient>${blurF(`${p}su`, sr * 0.03)}`;
  const glow = (k, a) => `<circle cx="${f(sx)}" cy="${f(sy)}" r="${f(m * k)}" fill="url(#${p}g)" opacity="${a}"/>`;
  const body = `<rect width="${w}" height="${h}" fill="url(#${p}s)"/>
${glow(0.36, 1)}
<circle cx="${f(sx)}" cy="${f(sy)}" r="${f(sr)}" fill="${C.sun}" filter="url(#${p}su)"/>
${layers}
${glow(0.34, 0.4)}
${fr.top}`;
  return svg(w, h, defs + fr.defs, body);
}
