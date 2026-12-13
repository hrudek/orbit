// Eigene, prozedural erzeugte Hintergründe für B+C (nur SVG, keine fremden Bilder).
// Jeder Hintergrund bekommt Breite, Höhe und die Horizontlinie `hy` (in px).
// Der Rahmen legt Filmkorn, Vignette und eine Lesbarkeits-Abdunklung darüber.

let uid = 0;
const f = (n) => n.toFixed(1);

function rng(seed) {
  let s = seed % 2147483647;
  if (s <= 0) s += 2147483646;
  return () => (s = (s * 16807) % 2147483647) / 2147483647;
}

// Kammlinie per Mittelpunktverschiebung.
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

// Weiche Kurve durch Punkte (Catmull-Rom als kubische Bézierkurven).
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

// 1 · Abendsee: Bergketten in der Dämmerung, darunter ein stiller See mit Spiegelung.
function abendsee(w, h, hy, p) {
  const r = rng(11), S = hy;
  const layers = [
    { base: hy - S * 0.26, amp: S * 0.28, c: '#7C5C8E', o: 0.6 },
    { base: hy - S * 0.15, amp: S * 0.22, c: '#4B3A68', o: 0.9 },
    { base: hy - S * 0.06, amp: S * 0.14, c: '#2A2145', o: 1 },
    { base: hy - S * 0.012, amp: S * 0.035, c: '#141128', o: 1 },
  ].map((l) => ({ ...l, d: fillTo(ridge(r, w, l.base, l.amp, 0.52, 8), w, hy + 0.5) }));
  const mtn = layers.map((l, i) => `<path d="${l.d}" fill="${l.c}" opacity="${l.o}"/>` + (i < 3 ? `<rect x="0" y="${f(l.base - S * 0.02)}" width="${w}" height="${f(hy - l.base + S * 0.02)}" fill="url(#${p}m)" opacity="${0.55 - i * 0.12}"/>` : '')).join('');
  const ripples = Array.from({ length: 46 }, () => {
    const y = hy + 3 + Math.pow(r(), 1.6) * (h - hy), x = r() * w, len = 12 + r() * w * 0.22 * (1 - (y - hy) / (h - hy) * 0.5);
    return `<rect x="${f(x - len / 2)}" y="${f(y)}" width="${f(len)}" height="${f(0.6 + (y - hy) / h * 1.6)}" fill="#F6C9A0" opacity="${f(0.05 + r() * 0.12)}"/>`;
  }).join('');
  return `<defs>${lin(`${p}s`, [[0, '#0B0C24'], [0.42, '#251E4A'], [0.72, '#6E4570'], [0.9, '#D48A78'], [1, '#F4C596']])}
${lin(`${p}m`, [[0, '#F0B6A0', 0], [1, '#E7A792', 0.9]])}
${lin(`${p}w`, [[0, '#3A2C55'], [0.25, '#1C1734'], [1, '#07060F']])}
<radialGradient id="${p}g" cx=".64" cy="${f(hy / h)}" r=".5" gradientTransform="translate(.64 ${f(hy / h)}) scale(1 ${f(w / h)}) translate(-.64 -${f(hy / h)})"><stop offset="0" stop-color="#FFE3B8" stop-opacity=".75"/><stop offset=".18" stop-color="#F3A27E" stop-opacity=".3"/><stop offset="1" stop-color="#F3A27E" stop-opacity="0"/></radialGradient>
<filter id="${p}b" x="0" y="0" width="100%" height="100%"><feGaussianBlur stdDeviation="0.6 3.5"/></filter>
<clipPath id="${p}c"><rect x="0" y="${f(hy)}" width="${w}" height="${f(h - hy)}"/></clipPath></defs>
<rect width="${w}" height="${f(hy + 1)}" fill="url(#${p}s)"/>
<rect width="${w}" height="${h}" fill="url(#${p}g)"/>
${mtn}
<rect x="0" y="${f(hy)}" width="${w}" height="${f(h - hy)}" fill="url(#${p}w)"/>
<g clip-path="url(#${p}c)"><g transform="translate(0 ${f(2 * hy)}) scale(1 -1)" opacity=".42" filter="url(#${p}b)"><rect width="${w}" height="${f(hy)}" fill="url(#${p}g)"/>${mtn}</g></g>
<rect x="0" y="${f(hy - 0.5)}" width="${w}" height="1.2" fill="#FFD2A6" opacity=".35"/>
${ripples}`;
}

// 2 · Polarlicht: Lichtvorhänge über einer flachen Hügelkette.
function polarlicht(w, h, hy, p) {
  const r = rng(29);
  const ribbon = (y0, amp, len, ph, k, grad) => {
    let s = '';
    for (let x = -10; x < w + 10; x += 3) {
      const t = x / w;
      const y = y0 + Math.sin(t * Math.PI * k + ph) * amp + Math.sin(t * 17 + ph * 3) * amp * 0.18;
      const l = len * (0.55 + 0.45 * Math.sin(t * Math.PI * 2.3 + ph * 2) ** 2) * (0.85 + r() * 0.3);
      s += `<rect x="${f(x)}" y="${f(y - l)}" width="3.4" height="${f(l)}" fill="url(#${grad})"/>`;
    }
    return s;
  };
  const S = hy;
  const curtains = ribbon(S * 0.62, S * 0.12, S * 0.42, 0.6, 1.6, `${p}a`) + ribbon(S * 0.4, S * 0.09, S * 0.3, 2.2, 1.1, `${p}vi`) + ribbon(S * 0.78, S * 0.06, S * 0.26, 4.1, 2.4, `${p}a`);
  const hills = [
    { base: hy - S * 0.05, amp: S * 0.06, c: '#08161C' },
    { base: hy, amp: S * 0.03, c: '#040B0F' },
  ].map((l) => `<path d="${fillTo(ridge(r, w, l.base, l.amp, 0.5, 7), w, h)}" fill="${l.c}"/>`).join('');
  return `<defs>${lin(`${p}s`, [[0, '#02060C'], [0.55, '#05141C'], [1, '#0C2A30']])}
<linearGradient id="${p}a" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#A27CFF" stop-opacity="0"/><stop offset=".45" stop-color="#7B8CFF" stop-opacity=".35"/><stop offset=".85" stop-color="#4DF0B0" stop-opacity=".9"/><stop offset="1" stop-color="#C9FFE6" stop-opacity=".95"/></linearGradient>
<linearGradient id="${p}vi" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#E06BFF" stop-opacity="0"/><stop offset=".6" stop-color="#9A72FF" stop-opacity=".45"/><stop offset="1" stop-color="#5FE3D0" stop-opacity=".7"/></linearGradient>
<filter id="${p}b" x="-10%" y="-20%" width="120%" height="140%"><feGaussianBlur stdDeviation="9"/></filter>
<filter id="${p}d" x="-10%" y="-20%" width="120%" height="140%"><feGaussianBlur stdDeviation="1.6"/></filter>
<radialGradient id="${p}h" cx=".5" cy="1" r=".7"><stop offset="0" stop-color="#2FD6A0" stop-opacity=".22"/><stop offset="1" stop-color="#2FD6A0" stop-opacity="0"/></radialGradient></defs>
<rect width="${w}" height="${h}" fill="url(#${p}s)"/>
<rect width="${w}" height="${f(hy)}" fill="url(#${p}h)"/>
<g filter="url(#${p}b)" opacity=".9">${curtains}</g>
<g filter="url(#${p}d)" opacity=".35" style="mix-blend-mode:screen">${curtains}</g>
${hills}`;
}

// 3 · Höhenlinien: topografische Linien um zwei Gipfel, nach unten ausblendend.
function hoehenlinien(w, h, hy, p) {
  const r = rng(7);
  const peaks = [{ x: w * 0.72, y: hy * 0.42, n: 30 }, { x: w * 0.12, y: hy * 0.95, n: 22 }];
  const step = Math.max(w, h) * 0.024;
  let lines = '';
  for (const pk of peaks) {
    const harm = Array.from({ length: 5 }, (_, j) => ({ a: 0.05 + r() * 0.09 / (j + 1), ph: r() * 6.28, drift: (r() - 0.5) * 0.25 }));
    for (let k = 1; k <= pk.n; k++) {
      const pts = [];
      for (let i = 0; i < 72; i++) {
        const th = (i / 72) * Math.PI * 2;
        let m = 1;
        harm.forEach((hh, j) => (m += hh.a * Math.sin((j + 2) * th + hh.ph + hh.drift * k)));
        const rad = k * step * m * (1 + k * 0.012);
        pts.push([pk.x + Math.cos(th) * rad * 1.15, pk.y + Math.sin(th) * rad * 0.85]);
      }
      pts.push(pts[0], pts[1], pts[2]);
      const major = k % 5 === 0;
      lines += `<path d="${smooth(pts)}" fill="none" stroke="${major ? '#C9D6FF' : '#9DB0F0'}" stroke-opacity="${major ? 0.42 : 0.2}" stroke-width="${major ? 1.2 : 0.8}"/>`;
    }
  }
  return `<defs>${lin(`${p}s`, [[0, '#0A0F22'], [0.6, '#10183A'], [1, '#0A0D1C']])}
<radialGradient id="${p}g" cx=".72" cy="${f(hy * 0.42 / h)}" r=".55"><stop offset="0" stop-color="#F2A27A" stop-opacity=".35"/><stop offset=".5" stop-color="#7A4D9A" stop-opacity=".18"/><stop offset="1" stop-color="#7A4D9A" stop-opacity="0"/></radialGradient>
${lin(`${p}f`, [[0, '#fff'], [0.55, '#fff', 0.9], [1, '#fff', 0.15]])}
<mask id="${p}k"><rect width="${w}" height="${h}" fill="url(#${p}f)"/></mask></defs>
<rect width="${w}" height="${h}" fill="url(#${p}s)"/>
<rect width="${w}" height="${h}" fill="url(#${p}g)"/>
<g mask="url(#${p}k)">${lines}</g>
<text x="${f(w * 0.72 + step * 5.6)}" y="${f(hy * 0.42 - step * 0.6)}" font-family="Liberation Mono,monospace" font-size="9" fill="#C9D6FF" opacity=".5">1 240</text>
<text x="${f(w * 0.12 + step * 10.4)}" y="${f(hy * 0.95 + step * 2)}" font-family="Liberation Mono,monospace" font-size="9" fill="#C9D6FF" opacity=".4">860</text>`;
}

// 4 · Dünenkamm: Sandrücken zur goldenen Stunde, mit Lichtkante auf jedem Kamm.
function duenenkamm(w, h, hy, p) {
  const r = rng(5), S = hy;
  const layers = [
    { y: hy - S * 0.1, amp: S * 0.09, n: 5, top: '#C9725A', bot: '#8A4251', o: 0.75 },
    { y: hy - S * 0.03, amp: S * 0.1, n: 4, top: '#B85A45', bot: '#5E2A3E', o: 1 },
    { y: hy + (h - hy) * 0.18, amp: S * 0.12, n: 4, top: '#8E3F37', bot: '#2E1428', o: 1 },
    { y: hy + (h - hy) * 0.5, amp: S * 0.14, n: 3, top: '#5A2630', bot: '#140A16', o: 1 },
  ];
  const dunes = layers.map((l, i) => {
    const pts = Array.from({ length: l.n + 1 }, (_, j) => [(j / l.n) * w * 1.1 - w * 0.05, l.y + (r() - 0.5) * l.amp * (j % 2 ? -1 : 1) - (j % 2 ? l.amp * 0.4 : 0)]);
    const top = smooth(pts);
    return `<linearGradient id="${p}d${i}" x1="0" y1="0" x2=".35" y2="1"><stop offset="0" stop-color="${l.top}"/><stop offset=".55" stop-color="${l.bot}"/></linearGradient>
<path d="${top} L${f(w * 1.05)} ${h} L${f(-w * 0.05)} ${h} Z" fill="url(#${p}d${i})" opacity="${l.o}"/>
<path d="${top}" fill="none" stroke="#FFC991" stroke-opacity="${0.55 - i * 0.1}" stroke-width="${1 + i * 0.4}"/>`;
  }).join('');
  return `<defs>${lin(`${p}s`, [[0, '#120B26'], [0.45, '#3E1F45'], [0.75, '#9E4B4E'], [0.92, '#E9915E'], [1, '#F7C27E']])}
<radialGradient id="${p}g" cx=".3" cy="${f((hy - S * 0.06) / h)}" r=".45"><stop offset="0" stop-color="#FFE7B8" stop-opacity=".9"/><stop offset=".08" stop-color="#FFC88A" stop-opacity=".55"/><stop offset=".4" stop-color="#F08A5E" stop-opacity=".15"/><stop offset="1" stop-color="#F08A5E" stop-opacity="0"/></radialGradient></defs>
<rect width="${w}" height="${h}" fill="url(#${p}s)"/>
<rect width="${w}" height="${h}" fill="url(#${p}g)"/>
<circle cx="${f(w * 0.3)}" cy="${f(hy - S * 0.06)}" r="${f(Math.min(w, h) * 0.035)}" fill="#FFF1D2" opacity=".9"/>
${dunes}`;
}

// 5 · Nebelwald: Hügel mit Nadelbäumen, Nebel zwischen den Schichten.
function nebelwald(w, h, hy, p) {
  const r = rng(3), S = hy;
  const cols = ['#6D8A8C', '#4C6A70', '#314C54', '#1C3138', '#0B171C'];
  let out = '';
  cols.forEach((c, i) => {
    const base = hy - S * 0.16 + i * (h - hy + S * 0.16) * 0.16;
    const pts = ridge(r, w, base, S * 0.08, 0.5, 6);
    const yAt = (x) => { const k = Math.min(pts.length - 2, Math.floor((x / w) * (pts.length - 1))); return pts[k][1]; };
    let trees = '';
    const th = S * (0.05 + i * 0.03), gap = 3 + i * 1.6;
    for (let x = -4; x < w + 4; x += gap * (0.6 + r() * 0.8)) {
      const y = yAt(Math.max(0, Math.min(w - 1, x))) + 2, ht = th * (0.6 + r() * 0.8), wd = ht * 0.3;
      trees += `M${f(x - wd / 2)} ${f(y)} L${f(x)} ${f(y - ht)} L${f(x + wd / 2)} ${f(y)} Z `;
    }
    out += `<path d="${fillTo(pts, w, h)}" fill="${c}"/><path d="${trees}" fill="${c}"/>`;
    if (i < cols.length - 1) out += `<rect x="0" y="${f(base - S * 0.12)}" width="${w}" height="${f(S * 0.2)}" fill="url(#${p}m)" opacity="${0.75 - i * 0.12}"/>`;
  });
  return `<defs>${lin(`${p}s`, [[0, '#0A141B'], [0.5, '#1B3039'], [0.85, '#58767A'], [1, '#9BB3AE']])}
${lin(`${p}m`, [[0, '#A9C1BC', 0], [0.6, '#A9C1BC', 0.55], [1, '#A9C1BC', 0]])}
<radialGradient id="${p}g" cx=".7" cy="${f(hy * 0.7 / h)}" r=".4"><stop offset="0" stop-color="#E9E2C8" stop-opacity=".35"/><stop offset="1" stop-color="#E9E2C8" stop-opacity="0"/></radialGradient></defs>
<rect width="${w}" height="${h}" fill="url(#${p}s)"/>
<rect width="${w}" height="${h}" fill="url(#${p}g)"/>
${out}`;
}

// 6 · Farbfeld: weiches, körniges Verlaufsnetz ohne Motiv.
function farbfeld(w, h, hy, p) {
  const m = Math.max(w, h);
  const blobs = [[0.18, 0.12, 0.55, '#4B32E0'], [0.92, 0.08, 0.5, '#FF7A59'], [0.66, 0.42, 0.45, '#C2358F'], [0.05, 0.62, 0.5, '#12607A'], [0.85, 0.9, 0.45, '#2A1B6B']];
  return `<defs><filter id="${p}b" x="-50%" y="-50%" width="200%" height="200%"><feGaussianBlur stdDeviation="${f(m * 0.12)}"/></filter></defs>
<rect width="${w}" height="${h}" fill="#0C0A1C"/>
<g filter="url(#${p}b)" opacity=".95">${blobs.map(([x, y, rr, c]) => `<ellipse cx="${f(x * w)}" cy="${f(y * h)}" rx="${f(rr * m * 0.62)}" ry="${f(rr * m * 0.45)}" fill="${c}"/>`).join('')}</g>`;
}

export const wallpapers = [
  { key: 'abendsee', name: 'Abendsee', fn: abendsee, grain: 0.16, text: 'Bergketten in der Dämmerung über einem stillen See mit Spiegelung.' },
  { key: 'polarlicht', name: 'Polarlicht', fn: polarlicht, grain: 0.14, text: 'Grün-violette Lichtvorhänge über einer flachen Hügelkette.' },
  { key: 'hoehenlinien', name: 'Höhenlinien', fn: hoehenlinien, grain: 0.12, text: 'Topografische Linien um zwei Gipfel, warmes Licht oben rechts.' },
  { key: 'duenenkamm', name: 'Dünenkamm', fn: duenenkamm, grain: 0.2, text: 'Sandrücken zur goldenen Stunde, mit Lichtkante auf jedem Kamm.' },
  { key: 'nebelwald', name: 'Nebelwald', fn: nebelwald, grain: 0.16, text: 'Nadelwald in fünf Schichten, Nebel zwischen den Hügeln.' },
  { key: 'farbfeld', name: 'Farbfeld', fn: farbfeld, grain: 0.26, text: 'Weiches, körniges Verlaufsnetz in Indigo, Koralle und Petrol.' },
];

// Gerahmter Hintergrund: Motiv, Filmkorn, Vignette und Abdunklung unter den Kacheln.
export function wallpaperBC(wp, w, h, { hy, calmFrom = 0.32 }) {
  const p = `wp${uid++}`;
  return `<svg class="wall" width="${w}" height="${h}" viewBox="0 0 ${w} ${h}" preserveAspectRatio="none" style="position:absolute;inset:0">
${wp.fn(w, h, hy, p)}
<defs><filter id="${p}_fn" x="0" y="0" width="100%" height="100%"><feTurbulence type="fractalNoise" baseFrequency=".9" numOctaves="2" seed="4" stitchTiles="stitch"/><feColorMatrix type="saturate" values="0"/></filter>
<radialGradient id="${p}_fv" cx=".5" cy=".45" r=".75"><stop offset=".55" stop-color="#000" stop-opacity="0"/><stop offset="1" stop-color="#000" stop-opacity=".5"/></radialGradient>
<linearGradient id="${p}_fq" x1="0" y1="0" x2="0" y2="1"><stop offset="${calmFrom}" stop-color="#05050C" stop-opacity="0"/><stop offset="${Math.min(1, calmFrom + 0.25)}" stop-color="#05050C" stop-opacity=".38"/><stop offset="1" stop-color="#05050C" stop-opacity=".62"/></linearGradient></defs>
<rect width="${w}" height="${h}" fill="url(#${p}_fq)"/>
<rect width="${w}" height="${h}" fill="url(#${p}_fv)"/>
<rect width="${w}" height="${h}" filter="url(#${p}_fn)" opacity="${wp.grain}" style="mix-blend-mode:overlay"/>
</svg>`;
}

// ── E · Bergsee: gemalte Seenlandschaft, hell (Dämmerung) und Nacht (blaue Stunde) ──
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

// Bergkette: spitze Gipfel (Dreiecksprofile) plus feine Kammstruktur.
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

// Uferwald: Bäume entlang einer Kurve von (x0,y0) nach (x1,y1), nach vorn größer.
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

// ── Runde 7: Alternativen zu Bergsee (Orbit, Dünen, Küste, Aurora), je hell und Nacht ──
// Alle Motive sind prozedurales SVG ohne fremde Bilder. Die obere Bildhälfte bleibt ruhig, damit Uhr
// und Eingabefeld lesbar sind; das Motiv liegt in der unteren Hälfte.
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

// Orbit: Planet mit weißem Ring und kleinem Mond, wie das App-Symbol.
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

// Dünen zur goldenen Stunde (hell) bzw. im Mondlicht (Nacht).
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
    // Leeseite: weicher Schatten unter dem Kamm, zur Sonne abgewandt (Licht von rechts).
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

// Steilküste mit Meer: Klippe links, Landzunge rechts im Dunst.
export function coast(w, h, { night = false } = {}) {
  const p = `co${uid++}`, r = rng(57), hy = h * 0.62;
  const C = night
    ? { sky: [[0, '#060B20'], [0.55, '#14204A'], [0.9, '#34406E'], [1, '#4F5582']], sun: '#EEF2FF', sunR: 0.02, glow: '#8EA2E0', glowA: 0.38,
        sea: [[0, '#45507E'], [0.25, '#1E2A58'], [1, '#050A20']], far: '#3A4472', near: '#0D1230', cap: '#141A3C', foam: '#C9D3FF', spark: '#DCE3FF', vig: '#000000', vigA: 0.5 }
    : { sky: [[0, '#B4C4E4'], [0.45, '#D6D6EC'], [0.8, '#F4DCD6'], [1, '#FBE4CF']], sun: '#FFF7E6', sunR: 0.045, glow: '#FFE3BE', glowA: 0.9,
        sea: [[0, '#F0D9CF'], [0.18, '#A9BCD6'], [0.6, '#5F86AE'], [1, '#2F5378']], far: '#A6A6CB', near: '#3B3A66', cap: '#4D5A72', foam: '#FFFFFF', spark: '#FFF6E4', vig: '#2E3E6A', vigA: 0.25 };
  const fr = frame(p, w, h, { vig: C.vig, vigA: C.vigA, grainA: 0.1 });
  const sx = w * 0.62, sy = hy - h * 0.08, L = h - hy;
  // Landzunge rechts, weit entfernt.
  const far = ridge(r, w * 0.5, 0, h * 0.02, 0.5, 6).map(([x, y]) => [w * 0.5 + x, hy - h * 0.035 * Math.sin(Math.PI * Math.min(1, x / (w * 0.5) * 1.2)) + y * 0.4]);
  // Klippe links: Oberkante fällt zum Meer ab, Wand steil.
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

// Aurora: hell als weicher Pastellverlauf, nachts als Polarlicht über einer flachen Hügelkante.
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

export const altWalls = [
  { key: 'bergsee', name: 'Bergsee', text: 'Current default: lake and mountains, dusk and blue hour.' },
  { key: 'orbit', name: 'Orbit', fn: orbit, text: 'Ringed planet and moon, like the app icon.' },
  { key: 'dunes', name: 'Dunes', fn: dunes, text: 'Dunes at golden hour, moonlit at night.' },
  { key: 'coast', name: 'Coast', fn: coast, text: 'Sea cliff and ocean, sun and moon path on the water.' },
  { key: 'aurora', name: 'Aurora', fn: aurora, text: 'Soft pastel gradient by day, northern lights at night.' },
];
