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
