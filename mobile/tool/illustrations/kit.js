// The drawing kit for the app's illustrations: number formatting, shapes,
// a puppet for faceless people drawn from joints, and travel props. Every
// function returns SVG markup in the 320 by 240 canvas, using only what
// flutter_svg draws: paths, basic shapes, groups with transforms,
// gradients and clip paths.

// Placeholders swapped for theme tokens at runtime (IllPalette in Dart).
const P = {
  accent: '#8B6CFF',
  deep: '#5B3FD9',
  soft: '#DCD3FF',
  surface: '#FDFDFE',
  surface2: '#E9EBF1',
  line: '#C9CDD8',
  ink: '#262A35',
  bg: '#F4F5F8',
  onAccent: '#FAF8FF',
};

// Bag hues (luggageColors in lib/models/trip.dart) and their shades.
const HUE = {
  sand: ['#E8C77E', '#CFA95C'],
  sky: ['#7CC4FF', '#56A3E6'],
  coral: ['#FF8A73', '#E56A54'],
  mint: ['#7FE3B5', '#57C795'],
  lilac: ['#B9A6FF', '#9A84EC'],
  rose: ['#F49AC1', '#DC77A3'],
  amber: ['#FFB547', '#E6962A'],
  slate: ['#9AA4B2', '#7C8798'],
};

// Skin tones, light to deep: [base, shade].
const SKIN = [
  ['#F7D5BD', '#E9B99A'],
  ['#EDB892', '#DA9D74'],
  ['#C98C63', '#B0744D'],
  ['#9C6343', '#835034'],
  ['#6E4331', '#583426'],
];

const HAIR = {
  black: '#211B1F',
  dark: '#33231C',
  brown: '#70472A',
  auburn: '#A9552F',
  blond: '#E3B860',
  grey: '#DAD5CD',
  plum: '#4A2C46',
};

// Fixed clothing colours that read on both the dark and light backdrops.
const CLOTH = {
  denim: ['#5476B4', '#425F96'],
  navy: ['#3E4C7A', '#323E66'],
  olive: ['#8C9457', '#737A45'],
  rust: ['#C9683E', '#AD5432'],
  cream: ['#F2E6CF', '#DDCDB0'],
  teal: ['#3E9C93', '#317F78'],
  plum: ['#8E4F86', '#763F6F'],
  mustard: ['#E2A93B', '#C68E27'],
  charcoal: ['#4B5163', '#3D4252'],
  white: ['#F6F7FA', '#DADDE5'],
};

const f = (v) => {
  const r = Math.round(v * 10) / 10;
  return Object.is(r, -0) ? '0' : String(r);
};
const pt = (p) => `${f(p[0])} ${f(p[1])}`;
const add = (a, b) => [a[0] + b[0], a[1] + b[1]];
const sub = (a, b) => [a[0] - b[0], a[1] - b[1]];
const mul = (a, k) => [a[0] * k, a[1] * k];
const len = (a) => Math.hypot(a[0], a[1]);
const norm = (a) => {
  const l = len(a) || 1;
  return [a[0] / l, a[1] / l];
};
const lerp = (a, b, t) => [a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t];
/** The point [d] along the way from [a] to [b]. */
const toward = (a, b, d) => add(a, mul(norm(sub(b, a)), d));

const attrs = (o = {}) =>
  Object.entries(o)
    .filter(([, v]) => v !== undefined && v !== null && v !== false)
    .map(([k, v]) => ` ${k}="${typeof v === 'number' ? f(v) : v}"`)
    .join('');

const path = (d, fill, o = {}) => `<path d="${d}"${attrs({ fill, ...o })}/>`;
const circle = (c, r, fill, o = {}) => `<circle${attrs({ cx: c[0], cy: c[1], r, fill, ...o })}/>`;
const ellipse = (c, rx, ry, fill, o = {}) => `<ellipse${attrs({ cx: c[0], cy: c[1], rx, ry, fill, ...o })}/>`;
const rect = (x, y, w, h, rx, fill, o = {}) => `<rect${attrs({ x, y, width: w, height: h, rx: rx || undefined, fill, ...o })}/>`;
const line = (a, b, stroke, width, o = {}) =>
  `<line${attrs({ x1: a[0], y1: a[1], x2: b[0], y2: b[1], stroke, 'stroke-width': width, 'stroke-linecap': 'round', ...o })}/>`;
const poly = (pts, stroke, width, o = {}) =>
  `<polyline points="${pts.map(pt).join(' ')}"${attrs({
    fill: 'none',
    stroke,
    'stroke-width': width,
    'stroke-linecap': 'round',
    'stroke-linejoin': 'round',
    ...o,
  })}/>`;
const g = (o, ...kids) => `<g${attrs(o)}>${kids.flat(Infinity).filter(Boolean).join('')}</g>`;
const tr = (x, y, ...kids) => g({ transform: `translate(${f(x)} ${f(y)})` }, kids);

let idCounter = 0;
const ids = { reset: () => (idCounter = 0), next: (p) => `${p}${++idCounter}` };
// Definitions (clip paths, gradients) collected while drawing a file.
let defs = [];
const takeDefs = () => {
  const d = defs;
  defs = [];
  return d;
};
const def = (markup) => defs.push(markup);

const linear = (stops, o = {}) => {
  const id = ids.next('g');
  def(
    `<linearGradient id="${id}"${attrs({ x1: 0, y1: 0, x2: 0, y2: 1, ...o })}>${stops
      .map(([off, color, op]) => `<stop offset="${off}" stop-color="${color}"${op === undefined ? '' : ` stop-opacity="${op}"`}/>`)
      .join('')}</linearGradient>`,
  );
  return `url(#${id})`;
};
const radial = (stops, o = {}) => {
  const id = ids.next('r');
  def(
    `<radialGradient id="${id}"${attrs({ cx: 0.5, cy: 0.5, r: 0.5, ...o })}>${stops
      .map(([off, color, op]) => `<stop offset="${off}" stop-color="${color}"${op === undefined ? '' : ` stop-opacity="${op}"`}/>`)
      .join('')}</radialGradient>`,
  );
  return `url(#${id})`;
};
const clip = (shape) => {
  const id = ids.next('c');
  def(`<clipPath id="${id}">${shape}</clipPath>`);
  return `url(#${id})`;
};

/** A limb segment: two circles joined by their outer tangents. */
function capsule(a, ra, b, rb) {
  const d = len(sub(b, a));
  if (d <= Math.abs(ra - rb) + 0.01) {
    const [c, r] = ra >= rb ? [a, ra] : [b, rb];
    return circlePath(c, r);
  }
  const th = Math.atan2(b[1] - a[1], b[0] - a[0]);
  const al = Math.acos((ra - rb) / d);
  const on = (c, r, ang) => [c[0] + r * Math.cos(ang), c[1] + r * Math.sin(ang)];
  const a1 = on(a, ra, th + al);
  const b1 = on(b, rb, th + al);
  const b2 = on(b, rb, th - al);
  const a2 = on(a, ra, th - al);
  return `M${pt(a1)}L${pt(b1)}A${f(rb)} ${f(rb)} 0 ${2 * al > Math.PI ? 1 : 0} 0 ${pt(b2)}L${pt(a2)}A${f(ra)} ${f(ra)} 0 ${
    2 * Math.PI - 2 * al > Math.PI ? 1 : 0
  } 0 ${pt(a1)}Z`;
}
const circlePath = (c, r) => `M${f(c[0] - r)} ${f(c[1])}a${f(r)} ${f(r)} 0 1 0 ${f(2 * r)} 0a${f(r)} ${f(r)} 0 1 0 ${f(-2 * r)} 0Z`;
/** A chain of capsules through [pts] with radii [rs]. */
const limb = (pts, rs) =>
  pts
    .slice(1)
    .map((p, i) => capsule(pts[i], rs[i], p, rs[i + 1]))
    .join('');

/** A rounded polygon: each corner cut with a quadratic curve of radius [r]. */
function roundPoly(pts, r) {
  const n = pts.length;
  let d = '';
  for (let i = 0; i < n; i++) {
    const p = pts[i];
    const prev = pts[(i - 1 + n) % n];
    const next = pts[(i + 1) % n];
    const rr = Array.isArray(r) ? r[i] : r;
    const a = toward(p, prev, Math.min(rr, len(sub(prev, p)) / 2));
    const b = toward(p, next, Math.min(rr, len(sub(next, p)) / 2));
    d += `${i === 0 ? 'M' : 'L'}${pt(a)}Q${pt(p)} ${pt(b)}`;
  }
  return d + 'Z';
}

/** A curly outline: [n] bumps round a circle. */
function bumpy(c, r, n, bump, start = 0) {
  let d = '';
  for (let i = 0; i <= n; i++) {
    const ang = start + (i / n) * Math.PI * 2;
    const p = [c[0] + r * Math.cos(ang), c[1] + r * Math.sin(ang)];
    if (i === 0) d += `M${pt(p)}`;
    else d += `A${f(bump)} ${f(bump)} 0 0 1 ${pt(p)}`;
  }
  return d + 'Z';
}

/** A four-pointed sparkle. */
const sparkle = (c, r, fill, o = {}) => {
  const [x, y] = c;
  const k = r * 0.16;
  return path(
    `M${f(x)} ${f(y - r)}Q${f(x + k)} ${f(y - k)} ${f(x + r)} ${f(y)}Q${f(x + k)} ${f(y + k)} ${f(x)} ${f(y + r)}Q${f(x - k)} ${f(y + k)} ${f(
      x - r,
    )} ${f(y)}Q${f(x - k)} ${f(y - k)} ${f(x)} ${f(y - r)}Z`,
    fill,
    o,
  );
};

/** A cloud resting on y = [c][1], [w] wide. */
const cloud = (c, w, fill, o = {}) => {
  const [x, y] = c;
  const h = w * 0.42;
  const l = x - w / 2;
  return path(
    `M${f(l + h * 0.5)} ${f(y)}A${f(h * 0.5)} ${f(h * 0.5)} 0 0 1 ${f(l + h * 0.42)} ${f(y - h * 0.98)}A${f(h * 0.62)} ${f(h * 0.62)} 0 0 1 ${f(
      l + w * 0.56,
    )} ${f(y - h * 1.18)}A${f(h * 0.5)} ${f(h * 0.5)} 0 0 1 ${f(l + w - h * 0.5)} ${f(y)}Z`,
    fill,
    o,
  );
};

/** Dots along a quadratic curve, for flight routes. */
function dots(a, ctrl, b, n, r, fill, o = {}) {
  let out = '';
  for (let i = 0; i <= n; i++) {
    const t = i / n;
    const p = [
      (1 - t) * (1 - t) * a[0] + 2 * (1 - t) * t * ctrl[0] + t * t * b[0],
      (1 - t) * (1 - t) * a[1] + 2 * (1 - t) * t * ctrl[1] + t * t * b[1],
    ];
    out += circle(p, r, fill, o);
  }
  return out;
}

// ---------------------------------------------------------------- people

/**
 * Hair, in head-local coordinates (head radius 12, facing +x).
 * Returns { back, cover, ears } markup; `back` goes behind the head and body,
 * `cover` over the head.
 */
function hairParts(style, color, skin, front) {
  const ear = front
    ? circle([-11.6, 2], 3, skin[1]) + circle([11.6, 2], 3, skin[1])
    : ellipse([-4.4, 2.8], 2.5, 3.3, skin[1]);
  const shortCover = path(
    'M10.6 -5.6C9.6 -12.2 3.6 -15.6 -2.6 -15C-9.6 -14.2 -14 -8 -13.2 -0.6C-12.8 4.6 -11.4 8.4 -8.8 10.6L-6.2 7.6C-6.6 3.4 -5.8 -0.6 -3.4 -3.2C-0.2 -6.2 5.2 -4.8 10.6 -5.6Z',
    color,
  );
  const frontCover = path(
    'M-12.8 2C-13.8 -9 -7 -15.6 0.4 -15.4C8 -15.2 14 -9.4 12.8 2C11.4 -3.4 8.6 -6.6 4.2 -7.6C0.2 -5.2 -6.4 -5.4 -10.4 -3.6C-11.6 -2 -12.4 0 -12.8 2Z',
    color,
  );
  switch (style) {
    case 'short':
      return { cover: shortCover, ear };
    case 'crop': // very short, close to the head
      return {
        cover: path(
          'M10.2 -6.4C8.6 -11.8 3.6 -13.8 -2 -13.4C-8.8 -12.8 -12.8 -7.4 -12.4 -1C-12.2 3.6 -11 7 -8.8 9.4L-6.6 7C-6.8 3 -6 -0.4 -3.8 -3C-0.8 -6 4.6 -5.6 10.2 -6.4Z',
          color,
        ),
        ear,
      };
    case 'bun':
      return { cover: circle([-6.6, -14.4], 5.6, color) + shortCover, ear };
    case 'ponytail':
      return {
        back: path('M-9.6 -9C-18.4 -9.4 -21.6 0.6 -19.8 9.4C-19 13.8 -16 16.6 -14.2 15.6C-16.4 9.4 -14.6 2 -8.6 -1Z', color),
        cover: shortCover,
        ear,
      };
    case 'long':
      return {
        back: path('M-11.8 -7C-15.6 3 -15.8 16 -13 25C-8.8 28.6 1.2 28.4 5.4 24.6L6.6 9C2.4 7 -1.6 3 -3.6 -1.6Z', color),
        cover: path(
          'M11 -4.6C10.4 -12.4 4 -16.4 -2.4 -16C-10.4 -15.4 -14.8 -8.4 -13.6 0C-13 5 -11.6 9.4 -8.6 12L-6 8C-6.6 3.6 -5.6 -0.6 -3 -3.4C0.2 -6 5.6 -3.6 11 -4.6Z',
          color,
        ),
        ear: '',
      };
    case 'bob':
      return {
        back: path('M-12.6 -4C-15 4 -14.4 12 -11 16.4C-7.4 18.4 -2.6 17.6 -0.6 15L0 6Z', color),
        cover: path(
          'M11 -4.4C10.4 -12.4 4 -16.4 -2.4 -16C-10.4 -15.4 -14.8 -8.4 -13.6 0C-13 5 -11.6 9.4 -8.6 12L-4 10.6C-5 6 -4.8 1 -2.6 -2.4C0.4 -5.6 5.6 -3.6 11 -4.4Z',
          color,
        ),
        ear: '',
      };
    case 'afro': {
      return {
        back: path(bumpy([-3, -4], 15.2, 13, 4.4, 0.3), color),
        cover: path('M10.8 -5C8 -8.8 3 -9.2 -1 -7C-3.6 -5.4 -4.8 -2 -4.2 2.2L-12.1 3.4A12.6 12.6 0 0 1 10.8 -5Z', color),
        ear: ellipse([-4.4, 3], 2.5, 3.3, skin[1]),
      };
    }
    case 'curly':
      return {
        cover:
          path(bumpy([-3.5, -6.5], 9.6, 9, 3.4, 0), color) +
          path('M10.4 -5.4C9 -11 4 -14 -1.6 -13.6C-1 -9 -1.6 -5.6 -3.8 -3C-0.4 -6 4.6 -4.6 10.4 -5.4Z', color) +
          path('M-12.6 -2C-12.8 3.6 -11.4 7.6 -8.8 10L-6.2 7.4C-6.6 3 -5.8 -0.4 -3.6 -3.2L-10 -8Z', color),
        ear,
      };
    case 'cap': {
      const [cap, brim] = color.cap;
      return {
        cover:
          path(
            'M10 -3C9.6 -6 7 -8 3 -7C-1 -6 -4.8 -3.8 -5.8 1L-6.4 7.6L-8.8 10.6C-11.4 8.4 -12.8 4.6 -13.2 -0.6Z',
            color.hair,
          ) +
          path('M-13.2 -1.8C-13.6 -10.6 -7 -15.8 0.2 -15.8C6.6 -15.8 11.6 -11.4 12.4 -4.6L-13 -1.2Z', cap) +
          path('M8 -5.6L20.6 -4.6C22.6 -4.4 22.6 -1.8 20.6 -1.8L9 -1.6Z', brim),
        ear,
      };
    }
    case 'hijab': {
      const [cloth, clothShade] = color;
      return {
        back: path('M-13 -6C-15.4 6 -15.2 18 -10.6 27L11 27C13.4 18 12 12 8.4 9Z', clothShade),
        cover:
          path('M12.6 -1.6C12.6 -11.6 5.6 -16.6 -1.6 -16.6C-9.8 -16.6 -15 -9.6 -15 -0.6C-15 9.6 -10.4 16.4 -4.6 19.8L9.6 15.6C11.8 11.4 12.6 6.4 12.6 -1.6Z', cloth) +
          ellipse([5, 1.4], 6.6, 9, skin[0]) +
          path('M-4.6 19.8C0 22 6 22.4 13.4 20.4C13.6 17.6 12.6 15.4 10.2 14.4C6 16.6 0.4 18.4 -4.6 19.8Z', clothShade),
        ear: '',
        noHead: true,
      };
    }
    case 'bald':
      return { cover: '', ear };
    case 'beard':
      return {
        cover:
          path(
            'M10.2 -6.4C8.6 -11.8 3.6 -13.8 -2 -13.4C-8.8 -12.8 -12.8 -7.4 -12.4 -1C-12.2 3.6 -11 7 -8.8 9.4L-6.6 7C-6.8 3 -6 -0.4 -3.8 -3C-0.8 -6 4.6 -5.6 10.2 -6.4Z',
            color,
          ) +
          path('M-3.2 4.4C-2.2 10 2.2 12.8 6.8 11.9C9.8 11.2 11.6 8.6 12 5.4C10.4 7.2 8.2 8.2 5.8 8.3C2.6 8.4 -0.4 7 -3.2 4.4Z', color),
        ear,
      };
    // Facing the viewer.
    case 'f-short':
      return { cover: frontCover, ear };
    case 'f-bun':
      return { cover: circle([0, -16.4], 6, color) + frontCover, ear };
    case 'f-long':
      return {
        back: path('M-14 -6C-16.4 6 -16 18 -13.6 26C-6 29 6 29 13.6 26C16 18 16.4 6 14 -6Z', color),
        cover: path(
          'M-13.4 4C-14.6 -8.6 -7.4 -15.8 0.2 -15.8C7.8 -15.8 14.8 -8.8 13.4 4C12.2 -2.6 8.4 -7.6 1.6 -8.6C1 -6.2 -0.6 -4.6 -2.6 -3.8C-6.6 -2.6 -11 -0.6 -13.4 4Z',
          color,
        ),
        ear: '',
      };
    case 'f-afro':
      return {
        back: path(bumpy([0, -5], 16.4, 14, 4.6, 0.2), color),
        cover: path('M-12.4 0.6C-12.8 -9 -6 -14.4 0 -14.4C6 -14.4 12.8 -9 12.4 0.6C10.2 -4.4 6 -6.6 0 -6.6C-6 -6.6 -10.2 -4.4 -12.4 0.6Z', color),
        ear: '',
      };
    case 'f-curly':
      return {
        cover: path(bumpy([0, -8.2], 11.6, 11, 3.6, 0.1), color) + frontCover,
        ear,
      };
    default:
      throw new Error(`hair ${style}`);
  }
}

/**
 * A faceless person drawn from joints, like a puppet.
 *
 * o.neck and o.hip: the top and bottom of the spine.
 * o.head: the head's centre (radius 12).
 * o.arms.back / o.arms.front: { elbow, hand, shoulder? } (front = nearer).
 * o.legs.back / o.legs.front: { knee, ankle, toe: 1 | -1, tilt }.
 * o.facing: 1 right, -1 left, 0 the viewer.
 * o.top: { color: [base, shade], sleeve: 'long' | 'short' | 'none' }.
 * o.bottom: { kind: 'pants' | 'shorts' | 'skirt', color: [base, shade], hem }.
 * Hooks: o.behind (behind everything), o.middle (between the body and the
 * front arm), o.held (over the front arm, like an object in the hand).
 */
function person(o) {
  const skin = SKIN[o.skin];
  const fc = o.facing ?? 1;
  const front = fc === 0;
  const N = o.neck;
  const H = o.hip;
  const u = norm(sub(H, N));
  const n = [u[1], -u[0]]; // to the right of the spine, seen upright
  const sw = o.shoulders ?? (front ? 15.5 : 11.5);
  const ww = o.waist ?? (front ? 13.2 : 10.5);
  const [shirt, shirtShade] = o.top.color;
  const sleeve = o.top.sleeve ?? 'long';
  const bottom = o.bottom ?? { kind: 'pants', color: CLOTH.denim };
  const [pants, pantsShade] = bottom.color;
  const shoe = o.shoes ?? ['#F6F7FA', '#C9CCD6'];
  const out = [`<!-- ${o.name ?? 'traveller'} -->`];

  // Shoulder joints: apart when facing the viewer, together in profile.
  const shoulderBack = o.arms.back.shoulder ?? (front ? add(add(N, mul(n, -(sw - 5.5))), mul(u, 6)) : add(add(N, mul(u, 6.5)), mul(n, -fc * 2)));
  const shoulderFront = o.arms.front.shoulder ?? (front ? add(add(N, mul(n, sw - 5.5)), mul(u, 6)) : add(add(N, mul(u, 6.5)), mul(n, fc * 1)));
  const hipBack = o.legs.back.hip ?? (front ? add(add(H, mul(n, -(ww - 5.5))), mul(u, 2)) : add(add(H, mul(u, 2)), mul(n, -fc * 2)));
  const hipFront = o.legs.front.hip ?? (front ? add(add(H, mul(n, ww - 5.5)), mul(u, 2)) : add(add(H, mul(u, 2)), mul(n, fc * 2)));

  const hair = hairParts(o.hair.style, o.hair.color, skin, front);
  const headT = `translate(${f(o.head[0])} ${f(o.head[1])})${!front && fc < 0 ? ' scale(-1 1)' : ''}${o.headTilt ? ` rotate(${o.headTilt})` : ''}`;

  const leg = (L, hipJ, shaded) => {
    const knee = L.knee;
    const ankle = L.ankle;
    const pc = shaded ? pantsShade : pants;
    const sk = shaded ? skin[1] : skin[0];
    const parts = [];
    const thigh = capsule(hipJ, 7.2, knee, 5.6);
    const shin = capsule(knee, 5.6, ankle, 4.4);
    if (bottom.kind === 'pants') {
      parts.push(path(thigh + shin, pc));
    } else if (bottom.kind === 'shorts') {
      const mid = lerp(hipJ, knee, 0.62);
      parts.push(path(shin + capsule(lerp(hipJ, knee, 0.5), 5.8, knee, 5.4), sk));
      parts.push(path(capsule(hipJ, 7.2, mid, 6.6), pc));
    } else {
      parts.push(path(thigh + shin, sk));
    }
    // Shoe: heel at the ankle, toe pointing [toe].
    const toe = L.toe ?? (front ? (shaded ? -1 : 1) * 0.35 : fc);
    const tilt = L.tilt ?? 0;
    const shoeD =
      Math.abs(toe) < 0.5
        ? 'M-5.6 -3.6Q-5.6 -6.4 -2.4 -6.4L2.4 -6.4Q5.6 -6.4 5.6 -3.6L6.2 1.6Q6.4 3.2 4.8 3.2L-4.8 3.2Q-6.4 3.2 -6.2 1.6Z'
        : 'M-4.8 -2.8Q-4.8 -6.2 -1.2 -6.2L3 -5.6Q11.2 -4.6 11.8 0.2L11.8 1.6Q11.8 3.2 10.2 3.2L-3.2 3.2Q-4.8 3.2 -4.8 1.6Z';
    const sx = Math.abs(toe) < 0.5 ? 1 : Math.sign(toe);
    parts.push(
      g(
        { transform: `translate(${pt(ankle)}) rotate(${f(tilt * sx)}) scale(${sx} 1)` },
        path(shoeD, shaded ? shoe[1] : shoe[0]),
        shoe[2] ? path('M-4.8 1.4L11.8 1.4L11.8 1.6Q11.8 3.2 10.2 3.2L-3.2 3.2Q-4.8 3.2 -4.8 1.6Z', shoe[2]) : '',
      ),
    );
    return parts.join('');
  };

  const arm = (A, sh, shaded) => {
    const el = A.elbow;
    const hd = A.hand;
    const wrist = toward(hd, el, 3.4);
    const sc = shaded ? shirtShade : shirt;
    const sk = shaded ? skin[1] : skin[0];
    const parts = [];
    const upper = capsule(sh, 5.3, el, 4.3);
    const fore = capsule(el, 4.3, wrist, 3.6);
    const sl = A.sleeve ?? sleeve;
    if (sl === 'long') {
      parts.push(path(upper + fore, sc));
      parts.push(circle(hd, 4.3, sk));
      parts.push(path(capsule(toward(wrist, el, 2.6), 4, wrist, 3.7), sc));
    } else {
      parts.push(path(upper + fore, sk));
      parts.push(circle(hd, 4.3, sk));
      if (sl === 'short') parts.push(path(capsule(sh, 6, lerp(sh, el, 0.6), 5.2), sc));
      if (sl === 'rolled') parts.push(path(upper + capsule(el, 4.6, lerp(el, wrist, 0.35), 4.3), sc));
    }
    if (A.cuff) parts.push(path(capsule(toward(wrist, el, 1.2), 3.9, wrist, 3.8), A.cuff));
    return parts.join('');
  };

  // Torso outline along the spine.
  const torsoPts = [
    add(N, mul(n, -sw)),
    add(N, mul(n, sw)),
    add(H, mul(n, ww)),
    add(H, mul(n, -ww)),
  ];
  const torsoD = roundPoly(torsoPts, [front ? 8 : 9, front ? 8 : 9, 3, 3]);

  out.push(o.behind ?? '');
  if (hair.back) out.push(g({ transform: headT }, hair.back));
  out.push(leg(o.legs.back, hipBack, true));
  out.push(o.behindArm ?? '');
  out.push(arm(o.arms.back, shoulderBack, true));
  out.push(o.behindBody ?? '');
  out.push(leg(o.legs.front, hipFront, false));

  // Hips: the top of the trousers or the skirt.
  if (bottom.kind === 'skirt') {
    const hem = bottom.hem ?? 0.55; // how far down the thighs
    const kneeMid = lerp(lerp(hipBack, o.legs.back.knee, hem), lerp(hipFront, o.legs.front.knee, hem), 0.5);
    const flare = (bottom.flare ?? 8) + ww;
    const down = norm(sub(kneeMid, H));
    const side = [down[1], -down[0]];
    out.push(
      path(
        roundPoly(
          [add(add(H, mul(n, -ww)), mul(u, -6)), add(add(H, mul(n, ww)), mul(u, -6)), add(kneeMid, mul(side, flare)), add(kneeMid, mul(side, -flare))],
          [2, 2, 3, 3],
        ),
        pants,
      ),
    );
  } else {
    out.push(path(roundPoly([add(add(H, mul(n, -ww)), mul(u, -6)), add(add(H, mul(n, ww)), mul(u, -6)), add(add(H, mul(n, ww)), mul(u, 7)), add(add(H, mul(n, -ww)), mul(u, 7))], 4), pants));
  }

  // Neck, torso with a shaded side, head.
  out.push(path(capsule(add(N, mul(u, 3)), 4.4, add(o.head, [0, 6]), 4), skin[1]));
  const torsoClip = clip(path(torsoD, '#000'));
  const shadeSide = front ? -1 : -fc;
  const shadeW = front ? 6 : 6.5;
  out.push(
    g(
      { 'clip-path': torsoClip },
      path(torsoD, shirt),
      path(
        roundPoly(
          [add(N, mul(n, shadeSide * (sw + 4))), add(N, mul(n, shadeSide * (sw - shadeW))), add(H, mul(n, shadeSide * (ww - shadeW + 1))), add(H, mul(n, shadeSide * (ww + 4)))],
          1,
        ),
        shirtShade,
      ),
      o.top.detail ? o.top.detail({ N, H, u, n, sw, ww }) : '',
    ),
  );
  out.push(o.overTorso ?? '');
  out.push(
    g(
      { transform: headT },
      hair.noHead ? '' : hair.ear && front ? hair.ear : '',
      hair.noHead ? '' : circle([0, 0], 12, skin[0]),
      hair.cover,
      !front && hair.ear ? hair.ear : '',
    ),
  );
  out.push(o.middle ?? '');
  out.push(arm(o.arms.front, shoulderFront, false));
  out.push(o.held ?? '');
  return out.join('');
}

// ---------------------------------------------------------------- props

/**
 * A rolling suitcase standing on [x, y] (the ground between its wheels).
 * o: { w, h, color: [base, shade], handle: 0..1 (how far it's pulled up), tag, rot, ribs }
 */
function suitcase(x, y, o) {
  const { w, h } = o;
  const [c, cs] = o.color;
  const r = o.r ?? Math.min(9, w * 0.2);
  const top = -h - 6;
  const parts = [];
  const handleUp = o.handle ?? 0;
  if (handleUp > 0) {
    const hh = handleUp * h * 0.7;
    const hx = w * 0.2;
    parts.push(rect(-hx - 1.4, top - hh, 2.8, hh + 4, 1.4, P.ink));
    parts.push(rect(hx - 1.4, top - hh, 2.8, hh + 4, 1.4, P.ink));
    parts.push(rect(-hx - 3.6, top - hh - 3, hx * 2 + 7.2, 6, 3, P.ink));
  }
  // Carry handle on top.
  if (o.carry !== false) parts.push(path(`M${f(-w * 0.16)} ${f(top + 1)}L${f(-w * 0.16)} ${f(top - 3)}Q${f(-w * 0.16)} ${f(top - 6)} ${f(-w * 0.16 + 3)} ${f(top - 6)}L${f(w * 0.16 - 3)} ${f(top - 6)}Q${f(w * 0.16)} ${f(top - 6)} ${f(w * 0.16)} ${f(top - 3)}L${f(w * 0.16)} ${f(top + 1)}`, 'none', { stroke: P.ink, 'stroke-width': 3, 'stroke-linecap': 'round', 'stroke-linejoin': 'round' }));
  // Wheels.
  parts.push(rect(-w / 2 + 4, -8, 7, 4, 1.5, P.ink));
  parts.push(rect(w / 2 - 11, -8, 7, 4, 1.5, P.ink));
  if (o.missingWheel !== 'left') parts.push(circle([-w / 2 + 7.5, -3.4], 3.4, P.ink));
  if (o.missingWheel !== 'right') parts.push(circle([w / 2 - 7.5, -3.4], 3.4, P.ink));
  // Body: the shaded side, then the face.
  const side = o.side ?? Math.max(4, w * 0.12);
  parts.push(rect(-w / 2, top, w, h, r, cs));
  parts.push(rect(-w / 2, top, w - side, h, r, c));
  // Ribs.
  const ribs = o.ribs ?? 2;
  const faceW = w - side;
  for (let i = 1; i <= ribs; i++) {
    const rx = -w / 2 + (faceW * i) / (ribs + 1);
    parts.push(rect(rx - 1.6, top + 7, 3.2, h - 14, 1.6, cs));
  }
  // A soft highlight down the left edge.
  parts.push(rect(-w / 2 + 3.5, top + 6, 2.6, h * 0.42, 1.3, '#FFFFFF', { opacity: 0.35 }));
  if (o.tag) parts.push(tag(o.tagAt ?? [w * 0.16 - 1, top - 2], o.tag));
  if (o.extra) parts.push(o.extra({ w, h, top, side }));
  const t = `translate(${f(x)} ${f(y)})${o.rot ? ` rotate(${f(o.rot)})` : ''}${o.scale ? ` scale(${o.scale})` : ''}`;
  return `<!-- suitcase -->${g({ transform: t }, parts)}`;
}

/** A luggage tag hanging from [at]: { color, heart, angle }. */
function tag(at, o) {
  const color = o.color ?? P.accent;
  const ang = o.angle ?? 18;
  const s = o.size ?? 1;
  // Marks that read on the tag: the accent's own ink, or white on a bag hue.
  const mark = color === P.accent ? P.onAccent : '#FFFFFF';
  return g(
    { transform: `translate(${pt(at)}) rotate(${ang}) scale(${s})` },
    path('M0 0C1 4 1.2 7 0.4 10', 'none', { stroke: P.ink, 'stroke-width': 1.4, 'stroke-linecap': 'round' }),
    path(roundPoly([[-5, 12], [-2, 9], [2, 9], [5, 12], [5, 26], [-5, 26]], 1.6), color),
    circle([0, 12.6], 1.3, P.ink),
    o.heart ? heart([0, 19.6], 3.4, o.heart) : rect(-3, 17, 6, 1.8, 0.9, mark) + rect(-3, 20.6, 4, 1.8, 0.9, mark),
  );
}

/** A heart centred on [c], [s] wide-ish. */
const heart = (c, s, fill, o = {}) =>
  g(
    { transform: `translate(${pt(c)}) scale(${f(s / 10)})` },
    path('M0 9C-6 4.6 -10 1.2 -10 -3.4C-10 -6.8 -7.4 -9 -4.6 -9C-2.6 -9 -1 -8 0 -6.2C1 -8 2.6 -9 4.6 -9C7.4 -9 10 -6.8 10 -3.4C10 1.2 6 4.6 0 9Z', fill, o),
  );

/** A plane flying right, centred on [c], [s] = scale. */
function plane(c, s, o = {}) {
  const body = o.body ?? P.surface;
  const bodyShade = o.bodyShade ?? P.surface2;
  const fin = o.fin ?? P.accent;
  return g(
    { transform: `translate(${pt(c)})${o.rot ? ` rotate(${o.rot})` : ''} scale(${s})` },
    // Far wing.
    path('M2 -2L-6 -15C-6.8 -16.4 -5.6 -17 -4.4 -16.4L10 -3Z', bodyShade),
    // Fuselage.
    path('M-28 -1.4C-28 -4.6 -25 -6 -21 -6L18 -6C25 -6 30 -3.6 31 0C30 3.4 25 5 18 5L-21 5C-25 5 -28 3 -28 -1.4Z', body),
    // Belly shade.
    path('M-27.6 0.6C-26.4 3.6 -24 5 -21 5L18 5C25 5 30 3.4 31 0Z', bodyShade),
    // Tail fin.
    path('M-20 -5.6L-25.6 -19C-26 -20.4 -24.6 -21 -23.6 -20.2L-13 -5.6Z', fin),
    path('M-27 -0.8L-34 -2.4C-35.4 -2.6 -35.4 -0.6 -34 -0.2L-26 1.6Z', fin, { opacity: 0.9 }),
    // Windows.
    ...[-14, -9, -4, 1, 6, 11].map((x) => circle([x, -1.6], 1.4, o.window ?? P.line)),
    path('M21 -4.4C24 -4.4 26.6 -3 27.8 -1.2L21 -1.2Z', o.window ?? P.line),
    // Near wing.
    path('M-2 1.6L-12 17.6C-12.8 19 -11.4 19.8 -10.2 19L10 2Z', fin),
  );
}

/** A paper plane flying right. */
function paperPlane(c, s, o = {}) {
  const a = o.color ?? P.accent;
  const d = o.shade ?? P.deep;
  return g(
    { transform: `translate(${pt(c)})${o.rot ? ` rotate(${o.rot})` : ''} scale(${s})` },
    path('M40 -10L-36 -2L-14 6Z', a),
    path('M40 -10L-14 6L-6 22Z', d),
    path('M40 -10L-14 6L-2 8Z', o.fold ?? a, { opacity: 0.7 }),
  );
}

/** A boarding pass, [w] x [h], top-left at [x, y]. */
function boardingPass(x, y, w, h, o = {}) {
  const stub = o.stub ?? w * 0.3;
  const notch = o.notch ?? P.soft;
  const parts = [];
  parts.push(rect(0, 0, w, h, 8, o.paper ?? P.surface));
  parts.push(path(`M0 8Q0 0 8 0L${f(w - 8)} 0Q${f(w)} 0 ${f(w)} 8L${f(w)} ${f(h * 0.27)}L0 ${f(h * 0.27)}Z`, o.band ?? P.accent));
  // Perforation between the pass and the stub.
  const px = w - stub;
  for (let yy = h * 0.27 + 6; yy < h - 4; yy += 6) parts.push(circle([px, yy], 1.2, P.line));
  parts.push(circle([px, 0], 4, notch));
  parts.push(circle([px, h], 4, notch));
  // Route: two codes and a plane.
  parts.push(rect(10, h * 0.38, w * 0.16, h * 0.13, 2, P.ink));
  parts.push(rect(px - 10 - w * 0.16, h * 0.38, w * 0.16, h * 0.13, 2, P.ink));
  parts.push(g({ transform: `translate(${f(px / 2)} ${f(h * 0.445)}) scale(${f(h / 120)})` }, path('M-10 -1.5L10 -1.5L16 0L10 1.5L-10 1.5Z', P.accent), path('M-2 0L-8 -10L-4 -10L6 0L-4 10L-8 10Z', P.accent)));
  // Lines of text.
  parts.push(rect(10, h * 0.62, w * 0.22, h * 0.06, 1.5, P.line));
  parts.push(rect(10 + w * 0.28, h * 0.62, w * 0.14, h * 0.06, 1.5, P.line));
  parts.push(rect(10, h * 0.76, w * 0.14, h * 0.06, 1.5, P.line));
  parts.push(rect(10 + w * 0.28, h * 0.76, w * 0.18, h * 0.06, 1.5, P.line));
  // Barcode on the stub.
  let bx = px + 7;
  const widths = [2, 1, 1, 2, 1, 3, 1, 1, 2, 1, 2, 1];
  let i = 0;
  while (bx < w - 7) {
    const bw = widths[i++ % widths.length] * (stub / 44);
    parts.push(rect(bx, h * 0.4, bw, h * 0.46, 0, P.ink));
    bx += bw + 1.6 * (stub / 44);
  }
  return g({ transform: `translate(${f(x)} ${f(y)})${o.rot ? ` rotate(${o.rot})` : ''}` }, parts);
}

/** A barcode, top-left at [x, y]. */
function barcode(x, y, w, h, fill) {
  const widths = [2, 1, 3, 1, 1, 2, 1, 2, 3, 1, 1, 2, 1];
  let bx = 0;
  let i = 0;
  const out = [];
  while (bx < w) {
    const bw = Math.min(widths[i++ % widths.length] * 1.2, w - bx);
    out.push(rect(bx, 0, bw, h, 0, fill));
    bx += bw + 1.6;
  }
  return tr(x, y, out);
}

/** A phone, portrait, top-left at [x, y]. */
function phone(x, y, w, h, o = {}) {
  const parts = [];
  parts.push(rect(0, 0, w, h, w * 0.18, o.body ?? P.ink));
  parts.push(rect(2.4, 2.4, w - 4.8, h - 4.8, w * 0.14, o.screen ?? P.surface));
  parts.push(rect(w / 2 - w * 0.14, 4.2, w * 0.28, 2.6, 1.3, o.body ?? P.ink));
  if (o.content) parts.push(o.content);
  return g({ transform: `translate(${f(x)} ${f(y)})${o.rot ? ` rotate(${o.rot})` : ''}` }, parts);
}

/** A shield with a tick, centred on [c]. */
function shield(c, s, o = {}) {
  return g(
    { transform: `translate(${pt(c)}) scale(${f(s / 20)})` },
    path('M0 -22C6 -18 12 -16.6 18 -16.6C18.8 -16.6 19.4 -16 19.4 -15.2L19.4 -2C19.4 9.6 11.4 18 0.6 22.6Q0 22.8 -0.6 22.6C-11.4 18 -19.4 9.6 -19.4 -2L-19.4 -15.2C-19.4 -16 -18.8 -16.6 -18 -16.6C-12 -16.6 -6 -18 0 -22Z', o.color ?? P.accent),
    path('M0 -22C6 -18 12 -16.6 18 -16.6C18.8 -16.6 19.4 -16 19.4 -15.2L19.4 -2C19.4 9.6 11.4 18 0.6 22.6Q0 22.8 0 22.6Z', o.shade ?? P.deep),
    poly([[-8, 0], [-2.4, 5.6], [8.6, -6]], o.tick ?? P.onAccent, 4.4),
  );
}

/** A ground shadow. */
const shadow = (c, rx, ry = 5, op = 0.14) => ellipse(c, rx, ry, P.ink, { opacity: op });

/** Confetti: small shapes in many colours, scattered round [c]. */
function confetti(pieces) {
  return pieces
    .map(([x, y, kind, color, rot]) => {
      const t = `translate(${f(x)} ${f(y)}) rotate(${rot ?? 0})`;
      if (kind === 'r') return g({ transform: t }, rect(-1.6, -4, 3.2, 8, 1.2, color));
      if (kind === 'c') return circle([x, y], 2.6, color);
      if (kind === 's') return g({ transform: t }, path('M-5 0Q-2.5 -4 0 0Q2.5 4 5 0', 'none', { stroke: color, 'stroke-width': 2.2, 'stroke-linecap': 'round' }));
      if (kind === 't') return g({ transform: t }, path('M0 -3.6L3.4 2.4L-3.4 2.4Z', color));
      return '';
    })
    .join('');
}

// The backdrop shapes; each scene picks one.
const BLOBS = [
  'M160 20C226 15 280 50 286 110C292 168 248 214 182 219C124 224 50 210 36 152C22 96 94 25 160 20Z',
  'M158 18C98 16 40 52 34 112C28 170 76 216 140 220C200 224 272 208 286 150C300 94 222 20 158 18Z',
  'M164 22C232 20 284 62 284 120C284 176 238 216 174 218C112 220 48 204 36 146C24 88 98 24 164 22Z',
];

module.exports = {
  BLOBS,
  P, HUE, SKIN, HAIR, CLOTH, f, pt, add, sub, mul, len, norm, lerp, toward, attrs,
  path, circle, ellipse, rect, line, poly, g, tr, ids, takeDefs, def, linear, radial, clip,
  capsule, circlePath, limb, roundPoly, bumpy, sparkle, cloud, dots,
  person, hairParts, suitcase, tag, heart, plane, paperPlane, boardingPass, barcode, phone, shield, shadow, confetti,
};
