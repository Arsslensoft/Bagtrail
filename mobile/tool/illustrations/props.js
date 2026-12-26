// More props: furniture, paper, devices and small things held in hands.
const K = require('./kit');
const { P, HUE, f, pt, path, circle, ellipse, rect, line, poly, g, tr, roundPoly, capsule, lerp, toward, SKIN } = K;

const BROWN = ['#C38E5A', '#A8754A'];
const CARD = ['#E3B676', '#C99A5A', '#F0CF98']; // cardboard face, side, top

/** A cardboard box standing on [x, y] (bottom centre). o: { w, h, depth, open, tape } */
function box(x, y, o) {
  const { w, h } = o;
  const d = o.depth ?? 8;
  const [face, side, top] = o.color ?? CARD;
  const parts = [];
  // Top face in perspective, shifted up-right.
  parts.push(path(`M${f(-w / 2)} ${f(-h)}L${f(-w / 2 + d)} ${f(-h - d)}L${f(w / 2 + d)} ${f(-h - d)}L${f(w / 2)} ${f(-h)}Z`, top));
  parts.push(path(`M${f(w / 2)} 0L${f(w / 2 + d)} ${f(-d)}L${f(w / 2 + d)} ${f(-h - d)}L${f(w / 2)} ${f(-h)}Z`, side));
  parts.push(rect(-w / 2, -h, w, h, 1.5, face));
  if (o.open) {
    // Flaps opened outwards.
    parts.push(path(`M${f(-w / 2)} ${f(-h)}L${f(-w / 2 - 8)} ${f(-h - 14)}L${f(-w / 2 + d - 4)} ${f(-h - d - 12)}L${f(-w / 2 + d)} ${f(-h - d)}Z`, side));
    parts.push(path(`M${f(w / 2)} ${f(-h)}L${f(w / 2 + 6)} ${f(-h - 16)}L${f(w / 2 + d + 8)} ${f(-h - d - 12)}L${f(w / 2 + d)} ${f(-h - d)}Z`, top));
    parts.push(path(`M${f(-w / 2 + 2)} ${f(-h)}L${f(-w / 2 + d + 1)} ${f(-h - d + 1)}L${f(w / 2 + d - 1)} ${f(-h - d + 1)}L${f(w / 2 - 1)} ${f(-h)}Z`, side, { opacity: 0.85 }));
    parts.push(path(`M${f(-w / 2)} ${f(-h)}L${f(-w / 2 - 6)} ${f(-h + 10)}L${f(w / 2 - 4)} ${f(-h + 10)}L${f(w / 2)} ${f(-h)}Z`, top));
  } else if (o.tape !== false) {
    parts.push(path(`M${f(-5 + d / 2)} ${f(-h - d / 2 - 0.5)}L${f(5 + d / 2)} ${f(-h - d / 2 - 0.5)}L${f(5)} ${f(-h)}L${f(-5)} ${f(-h)}Z`, '#FFFFFF', { opacity: 0.35 }));
    parts.push(rect(-5, -h, 10, h * 0.32, 0, '#FFFFFF', { opacity: 0.3 }));
  }
  if (o.label) parts.push(rect(-w / 2 + 6, -h * 0.55, w * 0.38, h * 0.26, 1.5, P.surface), rect(-w / 2 + 9, -h * 0.47, w * 0.24, 1.8, 0.9, P.line), rect(-w / 2 + 9, -h * 0.4, w * 0.16, 1.8, 0.9, P.line));
  return g({ transform: `translate(${f(x)} ${f(y)})${o.rot ? ` rotate(${o.rot})` : ''}` }, parts);
}

/** A passport, centred on [c]. */
function passport(c, s = 1, o = {}) {
  return g(
    { transform: `translate(${pt(c)})${o.rot ? ` rotate(${o.rot})` : ''} scale(${s})` },
    rect(-10, -13, 20, 26, 2.6, o.shade ?? P.deep),
    rect(-10, -13, 18, 26, 2.6, o.color ?? P.accent),
    circle([-1, -3], 4.6, 'none', { stroke: HUE.sand[0], 'stroke-width': 1.3 }),
    line([-5.6, -3], [3.6, -3], HUE.sand[0], 1),
    path('M-1 -7.6C-3 -5.2 -3 -0.8 -1 1.6C1 -0.8 1 -5.2 -1 -7.6Z', 'none', { stroke: HUE.sand[0], 'stroke-width': 1 }),
    rect(-5, 5.4, 8, 1.6, 0.8, HUE.sand[0]),
  );
}

/** A clipboard, top-left at [x, y], with ticked rows. */
function clipboard(x, y, w, h, o = {}) {
  const rows = o.rows ?? 3;
  const ticked = o.ticked ?? 2;
  const parts = [rect(0, 0, w, h, 4, BROWN[1]), rect(0, 0, w - 2.4, h, 4, BROWN[0]), rect(4, 7, w - 10, h - 11, 2, P.surface)];
  parts.push(rect(w / 2 - 10, -3, 20, 9, 3, P.ink), rect(w / 2 - 4.5, -5.5, 9, 5, 2.5, P.ink));
  const rowH = (h - 22) / rows;
  for (let i = 0; i < rows; i++) {
    const ry = 16 + i * rowH;
    if (i < ticked) {
      parts.push(rect(9, ry, 8, 8, 2, P.accent));
      parts.push(poly([[10.8, ry + 4.2], [12.6, ry + 6], [15.4, ry + 2.4]], P.onAccent, 1.5));
    } else {
      parts.push(rect(9, ry, 8, 8, 2, 'none', { stroke: P.line, 'stroke-width': 1.5 }));
    }
    parts.push(rect(21, ry + 1.4, w - 34 - (i % 2) * 6, 2.2, 1.1, P.line));
    parts.push(rect(21, ry + 5, (w - 34) * 0.55, 2.2, 1.1, P.line));
  }
  return g({ transform: `translate(${f(x)} ${f(y)})${o.rot ? ` rotate(${o.rot})` : ''}` }, parts);
}

/** A pencil from [a] (the end) to [b] (the tip). */
function pencil(a, b, color = HUE.amber[0]) {
  const tipBase = toward(b, a, 5);
  const capEnd = toward(a, b, 3.4);
  return [
    path(capsule(a, 2.4, tipBase, 2.4), color),
    path(capsule(a, 2.4, capEnd, 2.4), HUE.rose[0]),
    path(`M${pt(K.add(tipBase, rot90(K.norm(K.sub(b, a)), 2.4)))}L${pt(b)}L${pt(K.add(tipBase, rot90(K.norm(K.sub(b, a)), -2.4)))}Z`, '#F1D3A6'),
    circle(toward(b, a, 1.2), 1, P.ink),
  ].join('');
}
const rot90 = (v, k) => [-v[1] * k, v[0] * k];

/** A magnifier: lens centre [c], radius [r], handle toward [angle] degrees. */
function magnifier(c, r, angle, o = {}) {
  const a = (angle * Math.PI) / 180;
  const dir = [Math.cos(a), Math.sin(a)];
  const h1 = K.add(c, K.mul(dir, r + 2));
  const h2 = K.add(c, K.mul(dir, r + 2 + (o.handle ?? 22)));
  return [
    path(capsule(h1, 3, h2, 3.6), P.ink),
    circle(c, r, P.surface, { opacity: 0.55 }),
    path(`M${pt(K.add(c, [-r * 0.55, -r * 0.1]))}A${f(r * 0.56)} ${f(r * 0.56)} 0 0 1 ${pt(K.add(c, [-r * 0.08, -r * 0.56]))}`, 'none', { stroke: '#FFFFFF', 'stroke-width': 2.2, 'stroke-linecap': 'round', opacity: 0.8 }),
    circle(c, r, 'none', { stroke: o.rim ?? P.accent, 'stroke-width': 4.4 }),
    circle(c, r - 2.6, 'none', { stroke: P.deep, 'stroke-width': 1.2, opacity: 0.6 }),
  ].join('');
}

/** A cup of coffee standing on [c] (bottom centre). */
function cup(c, s = 1) {
  return g(
    { transform: `translate(${pt(c)}) scale(${s})` },
    path('M-5 -12L5 -12L4 0Q4 1 3 1L-3 1Q-4 1 -4 0Z', '#F6F7FA'),
    rect(-4.6, -8, 9.2, 4.6, 0.5, BROWN[0]),
    rect(-5.8, -14.4, 11.6, 3, 1.5, '#DADDE5'),
  );
}

/** A folder of papers, centred on [c]. */
function folder(c, s = 1, o = {}) {
  return g(
    { transform: `translate(${pt(c)})${o.rot ? ` rotate(${o.rot})` : ''} scale(${s})` },
    path('M-16 -12L-6 -12L-3 -15L15 -15Q16 -15 16 -14L16 11Q16 12 15 12L-15 12Q-16 12 -16 11Z', o.back ?? P.deep),
    rect(-12, -18, 22, 26, 1.5, P.surface, { transform: 'rotate(-6)' }),
    rect(-9, -13, 12, 1.8, 0.9, P.line, { transform: 'rotate(-6)' }),
    rect(-9, -9, 16, 1.8, 0.9, P.line, { transform: 'rotate(-6)' }),
    rect(-10, -16, 22, 26, 1.5, P.surface2, { transform: 'rotate(5)' }),
    path('M-16 -6L16 -6L16 11Q16 12 15 12L-15 12Q-16 12 -16 11Z', o.front ?? P.accent),
  );
}

/** A plug at [c] pointing toward [angle], with prongs. */
function plug(c, angle, color = P.ink) {
  return g(
    { transform: `translate(${pt(c)}) rotate(${angle})` },
    rect(9, -4.4, 8, 2.6, 1, '#B8BEC9'),
    rect(9, 1.8, 8, 2.6, 1, '#B8BEC9'),
    path('M-8 -6Q-8 -8 -6 -8L7 -8Q10 -8 10 -5L10 5Q10 8 7 8L-6 8Q-8 8 -8 6Z', color),
    rect(-14, -3.6, 8, 7.2, 2, color),
  );
}

/** A wall socket centred on [c]. */
function socket(c, s = 1) {
  return g(
    { transform: `translate(${pt(c)}) scale(${s})` },
    rect(-17, -17, 34, 34, 8, P.surface2),
    rect(-17, -17, 32, 32, 8, P.surface),
    circle([-1, -1], 10, P.surface2),
    ellipse([-5, -1], 1.8, 3.2, P.ink),
    ellipse([3, -1], 1.8, 3.2, P.ink),
  );
}

/** A trainer (sneaker) standing on [c], toe to the right. */
function sneaker(c, s = 1, color = HUE.coral) {
  return g(
    { transform: `translate(${pt(c)}) scale(${s})` },
    path('M-22 -4L-22 -20Q-22 -24 -18 -24L-8 -24Q-5 -24 -4 -21Q-2 -15 6 -13L16 -10Q24 -8 24 -2L24 -4Z', color[0]),
    path('M-22 -4L-22 -20Q-22 -24 -18 -24L-14 -24L-14 -4Z', color[1]),
    poly([[-6, -18], [-1, -16]], '#F6F7FA', 1.8),
    poly([[-4, -14], [1, -12.4]], '#F6F7FA', 1.8),
    path('M-23 -6L25 -6L25 -1Q25 1 23 1L-21 1Q-23 1 -23 -1Z', '#F6F7FA'),
    rect(-23, -2, 48, 3, 1.5, '#DADDE5'),
  );
}

/** Viewfinder corners round the box [x, y, w, h]. */
function frameCorners(x, y, w, h, color = P.accent, k = 10, width = 3) {
  return [
    poly([[x, y + k], [x, y], [x + k, y]], color, width),
    poly([[x + w - k, y], [x + w, y], [x + w, y + k]], color, width),
    poly([[x + w, y + h - k], [x + w, y + h], [x + w - k, y + h]], color, width),
    poly([[x + k, y + h], [x, y + h], [x, y + h - k]], color, width),
  ].join('');
}

/**
 * A hand holding a phone, in the phone's frame (phone 0..w x 0..h), seen
 * from the screen side: palm behind the right edge, thumb over it, fingers
 * peeking round the left edge. Place it with a transform.
 */
function phoneInHand(w, h, o) {
  const skin = SKIN[o.skin];
  const [sleeve, sleeveShade] = o.sleeve;
  const arm = [];
  // Forearm and sleeve, going off to the lower right.
  arm.push(path(capsule([w * 0.82, h * 0.86], 13, [w + 40, h + 70], 12), skin[0]));
  arm.push(path(capsule([w + 22, h + 42], 15.5, [w + 60, h + 110], 15), sleeve));
  arm.push(path(capsule([w + 20, h + 40], 15.6, [w + 26, h + 50], 15.6), sleeveShade));
  const parts = [];
  // Palm behind the phone.
  parts.push(ellipse([w * 0.78, h * 0.72], w * 0.42, h * 0.26, skin[1]));
  // Fingertips round the left edge.
  for (let i = 0; i < 3; i++) parts.push(path(capsule([w * 0.2, h * (0.5 + i * 0.11)], 4.2, [-2.6, h * (0.52 + i * 0.11)], 4), skin[1]));
  // The phone.
  parts.push(rect(0, 0, w, h, w * 0.17, P.ink));
  parts.push(rect(2.6, 2.6, w - 5.2, h - 5.2, w * 0.14, o.screen ?? P.surface));
  parts.push(rect(w / 2 - w * 0.13, 5, w * 0.26, 2.8, 1.4, P.ink));
  if (o.content) parts.push(o.content);
  // Fingertips over the left edge, and the thumb over the right.
  for (let i = 0; i < 3; i++) parts.push(path(capsule([3, h * (0.52 + i * 0.11)], 3.9, [-3.2, h * (0.52 + i * 0.11)], 3.9), skin[0]));
  parts.push(path(capsule([w + 6, h * 0.8], 6, [w - 7, h * 0.6], 4.6), skin[0]));
  // The arm is clipped to the backdrop, so it seems to reach in from beyond it.
  const t = o.transform;
  return g({ 'clip-path': K.clip(path(K.BLOBS[o.blob ?? 0], '#000')) }, g({ transform: t }, arm)) + g({ transform: t }, parts);
}

/** A shelf board from x0 to x1 at height y. */
const shelf = (x0, x1, y) => rect(x0, y, x1 - x0, 6, 2, BROWN[0]) + rect(x0, y + 4, x1 - x0, 2.4, 1.2, BROWN[1]);

/** A potted plant standing on [c]. */
function plant(c, s = 1) {
  return g(
    { transform: `translate(${pt(c)}) scale(${s})` },
    path('M0 -14C-10 -18 -16 -28 -12 -36C-6 -32 -2 -24 0 -14Z', '#4FA77F'),
    path('M0 -14C8 -20 16 -24 18 -34C10 -34 2 -26 0 -14Z', '#5DBB8F'),
    path('M0 -14C-2 -26 0 -38 6 -44C9 -34 6 -24 0 -14Z', '#46976F'),
    path('M-9 -14L9 -14L7 0L-7 0Z', HUE.coral[0]),
    rect(-10, -16, 20, 4, 2, HUE.coral[1]),
  );
}

module.exports = { BROWN, CARD, box, passport, clipboard, pencil, magnifier, cup, folder, plug, socket, sneaker, frameCorners, phoneInHand, shelf, plant };
