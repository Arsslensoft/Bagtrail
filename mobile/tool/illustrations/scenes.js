// The scenes, one function per Ill value. Ground line: y = 206.
const K = require('./kit');
const Pr = require('./props');
const { P, HUE, SKIN, HAIR, CLOTH, f, pt, person, suitcase, shadow, g, tr, path, circle, rect, ellipse, line, poly, sparkle, cloud, heart } = K;

const GROUND = 206;
const SHOES = {
  white: ['#F6F7FA', '#D3D7E0', '#C4C9D4'],
  dark: ['#3A3F4D', '#2E3240'],
  tan: ['#B9784A', '#9C6239'],
  coral: ['#FF8A73', '#E56A54', '#F6F7FA'],
  mint: ['#7FE3B5', '#57C795', '#F6F7FA'],
};

/** A standing pose facing [fc] at [x]: joints for person(). */
function standing(x, fc = 1, o = {}) {
  const lift = o.lift ?? 0;
  return {
    facing: fc,
    head: [x + 4 * fc, 75 - lift],
    neck: [x, 91 - lift],
    hip: [x - 2 * fc, 135 - lift],
    legs: {
      back: { knee: [x - 5 * fc, 170 - lift], ankle: [x - 7 * fc, 203 - lift] },
      front: { knee: [x + 2 * fc, 170 - lift], ankle: [x + 5 * fc, 203 - lift] },
    },
  };
}

/** Facing the viewer at [x]. */
function frontal(x, o = {}) {
  const lift = o.lift ?? 0;
  return {
    facing: 0,
    head: [x, 74 - lift],
    neck: [x, 90 - lift],
    hip: [x, 134 - lift],
    legs: {
      back: { knee: [x - 8, 170 - lift], ankle: [x - 9, 203 - lift] },
      front: { knee: [x + 8, 170 - lift], ankle: [x + 9, 203 - lift] },
    },
  };
}

const sparkles = (list) => list.map(([x, y, r, op]) => sparkle([x, y], r, P.accent, op ? { opacity: op } : {})).join('');
const twinkles = (list) => list.map(([x, y, r]) => circle([x, y], r, P.accent, { opacity: 0.45 })).join('');

/** A dotted rounded rectangle, for an empty slot. */
function dottedRect(x, y, w, h, r, step, dot, fill) {
  const pts = [];
  const per = 2 * (w + h - 4 * r) + 2 * Math.PI * r;
  const n = Math.round(per / step);
  for (let i = 0; i < n; i++) {
    let d = (i / n) * per;
    const seg = [
      [w - 2 * r, (t) => [x + r + t, y]],
      [(Math.PI * r) / 2, (t) => arcPt(x + w - r, y + r, r, -Math.PI / 2 + t / r)],
      [h - 2 * r, (t) => [x + w, y + r + t]],
      [(Math.PI * r) / 2, (t) => arcPt(x + w - r, y + h - r, r, t / r)],
      [w - 2 * r, (t) => [x + w - r - t, y + h]],
      [(Math.PI * r) / 2, (t) => arcPt(x + r, y + h - r, r, Math.PI / 2 + t / r)],
      [h - 2 * r, (t) => [x, y + h - r - t]],
      [(Math.PI * r) / 2, (t) => arcPt(x + r, y + r, r, Math.PI + t / r)],
    ];
    for (const [l, fn] of seg) {
      if (d <= l) {
        pts.push(fn(d));
        break;
      }
      d -= l;
    }
  }
  return pts.map((p) => circle(p, dot, fill)).join('');
}
const arcPt = (cx, cy, r, a) => [cx + r * Math.cos(a), cy + r * Math.sin(a)];

/** A small tick in a circle. */
const tickBubble = (c, r, fill = P.accent) =>
  circle(c, r, fill) + poly([[c[0] - r * 0.42, c[1] + r * 0.02], [c[0] - r * 0.1, c[1] + r * 0.34], [c[0] + r * 0.44, c[1] - r * 0.3]], P.onAccent, r * 0.26);

/** A small phone seen from the back, centred on [c]. */
const phoneBack = (c, rot = 0, s = 1) =>
  g({ transform: `translate(${pt(c)}) rotate(${rot}) scale(${s})` }, rect(-6.5, -11.5, 13, 23, 3, P.ink), circle([-2.4, -7], 1.9, P.line), circle([-2.4, -7], 0.9, P.accent));

/** A duffel bag resting on [c] (bottom centre). */
function duffel(c, w, color) {
  const h = w * 0.46;
  return g(
    { transform: `translate(${pt(c)})` },
    path(`M${f(-w * 0.2)} ${f(-h + 2)}Q0 ${f(-h - 14)} ${f(w * 0.2)} ${f(-h + 2)}`, 'none', { stroke: P.ink, 'stroke-width': 3, 'stroke-linecap': 'round' }),
    rect(-w / 2, -h, w, h, h / 2, color[0]),
    rect(-w / 2, -h * 0.42, w, h * 0.42, h * 0.21, color[1], { opacity: 0.6 }),
    rect(-w / 2 + h * 0.3, -h, 4, h, 0, color[1]),
    rect(w / 2 - h * 0.3 - 4, -h, 4, h, 0, color[1]),
    rect(-w * 0.3, -h + 3, w * 0.6, 2.4, 1.2, P.ink, { opacity: 0.5 }),
  );
}

/** Two arrows swapping places, centred on [c]. */
function swapArrows(c, s = 1) {
  return g(
    { transform: `translate(${pt(c)}) scale(${s})` },
    path('M-18 -6Q0 -18 18 -6', 'none', { stroke: P.accent, 'stroke-width': 3.4, 'stroke-linecap': 'round' }),
    path('M19.6 -13.6L19.4 -4.4L10.6 -6.6', 'none', { stroke: P.accent, 'stroke-width': 3.4, 'stroke-linecap': 'round', 'stroke-linejoin': 'round' }),
    path('M18 6Q0 18 -18 6', 'none', { stroke: P.deep, 'stroke-width': 3.4, 'stroke-linecap': 'round' }),
    path('M-19.6 13.6L-19.4 4.4L-10.6 6.6', 'none', { stroke: P.deep, 'stroke-width': 3.4, 'stroke-linecap': 'round', 'stroke-linejoin': 'round' }),
  );
}

/** A gear centred on [c]. */
function gear(c, r, fill, o = {}) {
  const teeth = 8;
  const pts = [];
  for (let i = 0; i < teeth * 4; i++) {
    const a = (i / (teeth * 4)) * Math.PI * 2;
    const rr = i % 4 < 2 ? r : r * 0.78;
    pts.push([c[0] + rr * Math.cos(a), c[1] + rr * Math.sin(a)]);
  }
  return path(K.roundPoly(pts, 1.2), fill, o) + circle(c, r * 0.36, P.soft);
}

/** A question mark drawn as a stroke, centred on [c]. */
const question = (c, s, color) =>
  g(
    { transform: `translate(${pt(c)}) scale(${s})` },
    path('M-6 -6C-6 -11 -2 -13 1 -13C5 -13 7 -10 7 -7C7 -2 1 -1 1 4', 'none', { stroke: color, 'stroke-width': 3.6, 'stroke-linecap': 'round' }),
    circle([1, 11], 2.3, color),
  );

module.exports = {
  trips_empty: () => ({
    blob: 0,
    scene: [
      shadow([150, GROUND + 1], 92, 5),
      // The suitcase, pulled along on its wheels.
      suitcase(108, GROUND, { w: 40, h: 60, color: HUE.coral, handle: 0.85, rot: 22, tag: { color: HUE.sand[0] }, ribs: 2 }),
      person({
        skin: 1,
        hair: { style: 'ponytail', color: HAIR.brown },
        facing: 1,
        head: [183, 75],
        neck: [179, 91],
        hip: [173, 135],
        top: { color: [P.accent, P.deep], sleeve: 'long' },
        bottom: { kind: 'pants', color: CLOTH.denim },
        shoes: SHOES.white,
        arms: {
          back: { elbow: [161, 113], hand: [144, 119] },
          front: { elbow: [188, 118], hand: [199, 132] },
        },
        legs: {
          back: { knee: [162, 168], ankle: [148, 199], tilt: -22 },
          front: { knee: [189, 166], ankle: [197, 203] },
        },
      }),
    ].join(''),
    float: () =>
      [
        K.dots([52, 92], [110, 30], [196, 46], 9, 1.8, P.accent, { opacity: 0.55 }),
        cloud([84, 70], 44, P.surface, { opacity: 0.9 }),
        cloud([262, 104], 36, P.surface, { opacity: 0.75 }),
        K.plane([234, 44], 0.8, { rot: -10 }),
        sparkles([[272, 150, 5], [56, 150, 3.6, 0.7]]),
      ].join(''),
  }),

  bags_empty: () => {
    const pose = frontal(100);
    return {
      blob: 1,
      scene: [
        shadow([172, GROUND + 1], 104, 5),
        suitcase(158, GROUND, { w: 40, h: 72, color: HUE.sky, ribs: 2, tag: { color: P.accent } }),
        suitcase(206, GROUND, { w: 34, h: 54, color: HUE.sand, ribs: 1 }),
        // A dotted space for the next bag.
        dottedRect(234, 150, 34, 50, 8, 5.2, 1.5, P.accent),
        path('M251 166L251 184M242 175L260 175', 'none', { stroke: P.accent, 'stroke-width': 3, 'stroke-linecap': 'round' }),
        person({
          skin: 4,
          hair: { style: 'f-afro', color: HAIR.black },
          ...pose,
          top: { color: CLOTH.mustard, sleeve: 'short' },
          bottom: { kind: 'pants', color: CLOTH.olive },
          shoes: SHOES.white,
          arms: {
            back: { elbow: [76, 116], hand: [89, 130] },
            front: { elbow: [126, 114], hand: [142, 125] },
          },
        }),
      ].join(''),
      float: () => [sparkles([[268, 120, 6], [222, 92, 3.6, 0.7], [52, 96, 4.4, 0.8]]), twinkles([[284, 168, 2], [40, 150, 2.2]])].join(''),
    };
  },

  packing_empty: () => {
    const shirt = g(
      { transform: 'translate(155 146) rotate(-6)' },
      rect(-16, -7, 32, 14, 3.4, HUE.coral[0]),
      rect(-16, 2, 32, 5, 2.4, HUE.coral[1]),
      path('M-5 -7L0 -2L5 -7Z', '#F6F7FA'),
    );
    return {
      blob: 0,
      scene: [
        shadow([170, GROUND + 1], 104, 5),
        // The open suitcase: the lid standing up behind, the base in front.
        rect(140, 104, 116, 78, 12, HUE.sky[1]),
        rect(146, 110, 104, 68, 8, P.surface2),
        rect(156, 120, 84, 22, 4, P.line, { opacity: 0.6 }),
        rect(154, 132, 88, 3, 1.5, HUE.sky[1]),
        // Clothes already inside.
        rect(160, 164, 36, 14, 3, HUE.mint[0]),
        rect(160, 170, 36, 8, 3, HUE.mint[1]),
        rect(202, 160, 34, 12, 3, P.accent),
        rect(204, 168, 32, 12, 3, HUE.amber[0]),
        rect(134, 174, 128, 32, 10, HUE.sky[0]),
        rect(134, 174, 128, 5, 2.5, HUE.sky[1]),
        rect(140, 182, 3, 18, 1.5, '#FFFFFF', { opacity: 0.35 }),
        person({
          skin: 0,
          hair: { style: 'bun', color: HAIR.auburn },
          facing: 1,
          head: [116, 103],
          neck: [106, 118],
          hip: [86, 160],
          top: { color: [P.accent, P.deep], sleeve: 'rolled' },
          bottom: { kind: 'pants', color: CLOTH.denim },
          shoes: SHOES.white,
          arms: {
            back: { elbow: [124, 138], hand: [142, 144] },
            front: { elbow: [126, 146], hand: [146, 152] },
          },
          legs: {
            back: { knee: [98, 199], ankle: [72, 192], tilt: 62 },
            front: { knee: [120, 166], ankle: [118, 202] },
          },
          middle: shirt,
        }),
      ].join(''),
      float: () => {
        const tee = (c, rot, color) =>
          g(
            { transform: `translate(${pt(c)}) rotate(${rot})` },
            path('M-12 -10L-5 -13Q0 -9 5 -13L12 -10L17 -2L10.5 0.6L10.5 12L-10.5 12L-10.5 0.6L-17 -2Z', color[0]),
            rect(-10.5, 8, 21, 4, 1, color[1]),
          );
        return [tee([236, 68], 14, HUE.rose), sparkles([[198, 58, 5], [278, 108, 3.8, 0.8], [60, 92, 4.4, 0.7]]), twinkles([[96, 60, 2]])].join('');
      },
    };
  },

  scan: () => {
    const w = 58;
    const h = 110;
    // The viewfinder on the screen.
    const screen = [
      rect(3, 3, w - 6, h - 6, 9, P.ink, { opacity: 0.9 }),
      Pr.frameCorners(12, 34, w - 24, 34, P.accent, 7, 2.4),
      K.barcode(17, 41, w - 34, 20, P.surface),
      rect(10, 50, w - 20, 2.4, 1.2, P.accent),
      rect(16, h - 22, w - 32, 6, 3, P.accent),
    ].join('');
    const beam = K.linear([[0, P.accent, 0.5], [1, P.accent, 0.08]], { x1: 1, y1: 0, x2: 0, y2: 0 });
    return {
      blob: 2,
      scene: [
        shadow([110, GROUND + 1], 46, 4.4),
        suitcase(108, GROUND, { w: 50, h: 66, color: HUE.sand, ribs: 2 }),
        // The paper bag tag looped on the handle, its barcode facing out.
        path('M104 133Q108 126 112 133', 'none', { stroke: P.surface2, 'stroke-width': 3 }),
        rect(98, 134, 24, 50, 3, P.surface),
        ...[0, 1, 2, 3, 4, 5, 6, 7, 8, 9].map((i) => rect(102, 144 + i * 3.2, 16, i % 3 === 0 ? 2 : 1.2, 0, P.ink)),
        rect(102, 178, 10, 2, 1, P.line),
        // The beam from the phone to the tag.
        path('M166 70L166 108L122 186L122 134Z', beam),
        rect(94, 158.5, 32, 2.6, 1.3, P.accent),
        Pr.phoneInHand(w, h, { skin: 2, sleeve: [P.accent, P.deep], content: screen, transform: 'translate(168 40) rotate(-6)', blob: 2 }),
      ].join(''),
      float: () => [sparkles([[250, 40, 5], [64, 70, 4.4, 0.8], [70, 120, 2.8, 0.6]]), twinkles([[276, 168, 2], [146, 30, 2]])].join(''),
    };
  },

  boarding_pass: () => {
    const pose = standing(108);
    return {
      blob: 1,
      scene: [
        shadow([110, GROUND + 1], 48, 5),
        person({
          skin: 3,
          hair: { style: 'beard', color: HAIR.black },
          ...pose,
          top: { color: HUE.sky, sleeve: 'long' },
          bottom: { kind: 'pants', color: CLOTH.cream },
          shoes: SHOES.dark,
          arms: {
            back: { elbow: [100, 117], hand: [101, 138] },
            front: { elbow: [134, 104], hand: [160, 98] },
          },
          middle: K.boardingPass(150, 52, 130, 64, { rot: -10 }),
        }),
      ].join(''),
      float: () =>
        [
          K.dots([46, 120], [60, 40], [146, 30], 8, 1.8, P.accent, { opacity: 0.5 }),
          K.plane([178, 34], 0.55, { rot: 8 }),
          cloud([270, 162], 34, P.surface, { opacity: 0.75 }),
          sparkles([[290, 70, 5], [214, 140, 3.4, 0.8], [56, 160, 4, 0.7]]),
        ].join(''),
    };
  },

  tag_guard: () => {
    const pose = standing(80);
    return {
      blob: 0,
      scene: [
        shadow([170, GROUND + 1], 118, 5),
        // The check-in desk, its screen turned to the traveller.
        rect(246, 116, 10, 10, 2, P.ink),
        rect(228, 88, 46, 31, 5, P.ink),
        rect(231.5, 91.5, 39, 24, 3, P.accent, { opacity: 0.35 }),
        rect(236, 96, 18, 3, 1.5, P.accent),
        rect(236, 102, 28, 2.4, 1.2, P.surface, { opacity: 0.7 }),
        rect(236, 107, 20, 2.4, 1.2, P.surface, { opacity: 0.7 }),
        rect(198, 132, 86, 74, 6, P.surface2),
        rect(198, 148, 86, 7, 0, P.accent),
        rect(190, 124, 100, 11, 4, P.surface),
        // The belt, and the bag on it.
        rect(118, 186, 80, 20, 4, P.surface2),
        rect(116, 180, 84, 8, 4, P.ink),
        ...[126, 142, 158, 174, 190].map((x) => circle([x, 196], 2.2, P.line)),
        suitcase(158, 181, { w: 40, h: 52, color: HUE.amber, ribs: 2, tag: { color: P.accent, heart: P.onAccent, size: 1.25 }, tagAt: [5, -60] }),
        Pr.frameCorners(132, 104, 52, 78, P.accent, 9, 2.8),
        person({
          skin: 2,
          hair: { style: 'hijab', color: [P.deep, P.accent] },
          ...pose,
          top: { color: CLOTH.cream, sleeve: 'long' },
          bottom: { kind: 'skirt', color: CLOTH.teal, hem: 1.12, flare: 6 },
          shoes: SHOES.dark,
          arms: {
            back: { elbow: [92, 120], hand: [104, 108] },
            front: { elbow: [96, 122], hand: [108, 110] },
          },
          held: phoneBack([110, 102], 8),
        }),
      ].join(''),
      float: () => [K.shield([158, 66], 20), sparkles([[190, 50, 4.4], [124, 54, 3, 0.8], [44, 120, 4, 0.7]]), twinkles([[290, 76, 2.2]])].join(''),
    };
  },

  arrival: () => {
    const pose = standing(78);
    return {
      blob: 2,
      scene: [
        // The sign over the belt.
        line([172, 0], [172, 28], P.line, 2),
        line([226, 0], [226, 28], P.line, 2),
        rect(156, 26, 86, 30, 7, P.ink),
        g({ transform: 'translate(176 41)' }, rect(-7, -8, 14, 15, 3, P.accent), rect(-3, -11, 6, 4, 1.5, 'none', { stroke: P.accent, 'stroke-width': 1.6 })),
        rect(194, 38, 36, 3, 1.5, P.line),
        rect(194, 44, 24, 3, 1.5, P.line),
        // The hatch the bags come out of, its rubber flaps hanging.
        path('M254 172L254 126Q254 108 272 108L284 108Q302 108 302 126L302 172Z', P.surface2),
        path('M261 172L261 128Q261 116 273 116L283 116Q295 116 295 128L295 172Z', P.ink),
        ...[265, 271, 277, 283, 289].map((x) => rect(x - 2, 120, 4, 48, 2, P.line, { opacity: 0.45 })),
        shadow([186, GROUND + 1], 112, 5),
        // The carousel.
        rect(112, 178, 190, 28, 10, P.surface2),
        rect(106, 166, 202, 18, 9, P.ink),
        ...[0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11].map((i) => rect(116 + i * 15.6, 169, 2, 12, 1, P.line, { opacity: 0.35 })),
        suitcase(160, 174, { w: 32, h: 44, color: HUE.amber, ribs: 1 }),
        duffel([214, 174], 46, HUE.rose),
        suitcase(262, 174, { w: 28, h: 36, color: HUE.mint, ribs: 1 }),
        shadow([80, GROUND + 1], 34, 4.4),
        person({
          skin: 0,
          hair: { style: 'short', color: HAIR.blond },
          ...pose,
          top: { color: CLOTH.teal, sleeve: 'long' },
          bottom: { kind: 'pants', color: CLOTH.denim },
          shoes: SHOES.coral,
          arms: {
            back: { elbow: [74, 117], hand: [76, 139] },
            front: { elbow: [90, 122], hand: [98, 110] },
          },
          held: Pr.cup([98, 114], 1),
        }),
      ].join(''),
      float: () => [K.plane([70, 46], 0.6, { rot: 12 }), cloud([120, 66], 30, P.surface, { opacity: 0.75 }), sparkles([[286, 76, 4.4], [40, 110, 3.4, 0.7]])].join(''),
    };
  },

  found_tag: () => {
    const finder = standing(94);
    const owner = standing(226, -1);
    return {
      blob: 0,
      scene: [
        shadow([160, GROUND + 1], 106, 5),
        person({
          name: 'finder',
          skin: 4,
          hair: { style: 'crop', color: HAIR.black },
          ...finder,
          top: { color: CLOTH.rust, sleeve: 'short' },
          bottom: { kind: 'pants', color: CLOTH.denim },
          shoes: SHOES.white,
          arms: {
            back: { elbow: [88, 117], hand: [90, 139] },
            front: { elbow: [122, 112], hand: [150, 108] },
          },
        }),
        suitcase(160, GROUND, { w: 44, h: 62, color: HUE.mint, handle: 0.7, ribs: 2, tag: { color: P.surface, heart: P.accent, size: 1.5 }, tagAt: [8, -66] }),
        person({
          name: 'owner',
          skin: 1,
          hair: { style: 'long', color: HAIR.dark },
          ...owner,
          top: { color: [P.accent, P.deep], sleeve: 'long' },
          bottom: { kind: 'skirt', color: CLOTH.olive, hem: 0.9 },
          shoes: SHOES.white,
          arms: {
            back: { elbow: [236, 116], hand: [234, 137] },
            front: { elbow: [198, 112], hand: [170, 108] },
          },
        }),
      ].join(''),
      float: () =>
        [heart([160, 58], 14, P.accent), heart([190, 40], 8, P.accent, { opacity: 0.7 }), heart([132, 38], 6, P.accent, { opacity: 0.5 }), sparkles([[276, 66, 4.4], [50, 80, 4, 0.7]])].join(''),
    };
  },

  customs: () => {
    const traveller = standing(126);
    const stamp = g({ transform: 'translate(225 106) rotate(-6)' }, rect(-3.2, -2, 6.4, 13, 3.2, P.ink), rect(-8.5, 9, 17, 5.4, 2, P.ink), rect(-8.5, 13.4, 17, 2.8, 1.2, P.accent));
    return {
      blob: 1,
      scene: [
        shadow([170, GROUND + 1], 112, 5),
        // The officer, behind the desk.
        person({
          name: 'officer',
          skin: 3,
          hair: { style: 'cap', color: { hair: HAIR.black, cap: [CLOTH.navy[0], P.ink] } },
          facing: -1,
          head: [248, 80],
          neck: [252, 96],
          hip: [254, 150],
          top: { color: CLOTH.denim, sleeve: 'long' },
          arms: {
            back: { elbow: [266, 122], hand: [258, 132] },
            front: { elbow: [242, 124], hand: [226, 106] },
          },
          legs: { back: { knee: [250, 180], ankle: [250, 200] }, front: { knee: [256, 180], ankle: [256, 200] } },
          middle: stamp,
        }),
        rect(196, 132, 96, 74, 6, P.surface2),
        rect(196, 150, 96, 5, 0, P.line),
        rect(188, 124, 110, 11, 4, P.surface),
        person({
          skin: 2,
          hair: { style: 'curly', color: HAIR.dark },
          ...traveller,
          top: { color: [P.accent, P.deep], sleeve: 'long' },
          bottom: { kind: 'pants', color: CLOTH.cream },
          shoes: SHOES.mint,
          arms: {
            back: { elbow: [120, 118], hand: [122, 140] },
            front: { elbow: [152, 112], hand: [178, 114] },
          },
          held: Pr.passport([184, 110], 1, { rot: 12 }),
        }),
      ].join(''),
      float: () =>
        [
          g(
            { transform: 'translate(268 52) rotate(-12)' },
            circle([0, 0], 13, 'none', { stroke: P.accent, 'stroke-width': 2.4 }),
            circle([0, 0], 8.6, 'none', { stroke: P.accent, 'stroke-width': 1.2 }),
            K.plane([0, 0], 0.18),
          ),
          sparkles([[60, 74, 5], [176, 52, 3.6, 0.8], [46, 160, 3.4, 0.6]]),
        ].join(''),
    };
  },

  packing_list: () => {
    const pose = standing(112);
    return {
      blob: 2,
      scene: [
        shadow([170, GROUND + 1], 104, 5),
        suitcase(224, GROUND, { w: 46, h: 66, color: HUE.amber, handle: 0.35, ribs: 2, tag: { color: HUE.sky[0] } }),
        // Folded clothes waiting.
        rect(256, 194, 30, 12, 3, HUE.mint[0]),
        rect(258, 183, 26, 11, 3, P.accent),
        rect(256, 173, 28, 10, 3, HUE.rose[0]),
        person({
          skin: 3,
          hair: { style: 'bob', color: HAIR.black },
          ...pose,
          top: { color: HUE.coral, sleeve: 'long' },
          bottom: { kind: 'pants', color: CLOTH.denim },
          shoes: SHOES.white,
          arms: {
            back: { elbow: [116, 126], hand: [134, 136] },
            front: { elbow: [128, 126], hand: [148, 116] },
          },
          middle: Pr.clipboard(126, 90, 42, 54, { rot: -10, rows: 3, ticked: 2 }) + Pr.pencil([160, 96], [150, 117]),
        }),
      ].join(''),
      float: () => [tickBubble([186, 56], 9), tickBubble([214, 84], 6, P.deep), sparkles([[60, 76, 5], [284, 104, 3.6, 0.8]]), twinkles([[150, 40, 2.2]])].join(''),
    };
  },

  return_check: () => {
    const pose = frontal(160);
    return {
      blob: 0,
      scene: [
        shadow([160, GROUND + 1], 100, 5),
        suitcase(104, GROUND, { w: 42, h: 62, color: HUE.coral, handle: 0.62, ribs: 2, tag: { color: HUE.sand[0] } }),
        suitcase(216, GROUND, { w: 42, h: 62, color: HUE.coral, handle: 0.62, ribs: 2, tag: { color: P.accent } }),
        person({
          skin: 1,
          hair: { style: 'f-short', color: HAIR.brown },
          ...pose,
          top: { color: [P.accent, P.deep], sleeve: 'short' },
          bottom: { kind: 'pants', color: CLOTH.olive },
          shoes: SHOES.white,
          arms: {
            back: { elbow: [130, 112], hand: [108, 111] },
            front: { elbow: [190, 112], hand: [212, 111] },
          },
        }),
      ].join(''),
      float: () => [swapArrows([160, 44], 0.9), sparkles([[60, 70, 4.6], [262, 64, 4, 0.8]]), twinkles([[290, 150, 2], [32, 140, 2]])].join(''),
    };
  },

  claim_pack: () => {
    const pose = standing(214, -1);
    const strip = () => [rect(-13, -4.5, 26, 9, 4.5, '#F2D2AE'), rect(-4, -4.5, 8, 9, 1, '#E3BC92')];
    const plaster = g({ transform: 'translate(96 152) rotate(-30)' }, strip(), g({ transform: 'rotate(80)' }, strip()));
    return {
      blob: 2,
      scene: [
        shadow([150, GROUND + 1], 108, 5),
        suitcase(104, GROUND - 3, {
          w: 50,
          h: 66,
          color: HUE.sky,
          ribs: 2,
          rot: -9,
          missingWheel: 'left',
          extra: () => poly([[2, -64], [-4, -54], [3, -46], [-3, -36], [2, -28]], P.ink, 2.2, { opacity: 0.75 }),
        }),
        plaster,
        // The wheel that came off.
        circle([58, 202], 4, P.ink),
        circle([58, 202], 1.4, P.line),
        person({
          skin: 4,
          hair: { style: 'bun', color: HAIR.black },
          ...pose,
          top: { color: CLOTH.teal, sleeve: 'long' },
          bottom: { kind: 'pants', color: CLOTH.cream },
          shoes: SHOES.dark,
          arms: {
            back: { elbow: [222, 120], hand: [206, 118] },
            front: { elbow: [204, 126], hand: [188, 120] },
          },
          held: Pr.folder([184, 112], 1.05, { rot: -8 }),
        }),
      ].join(''),
      float: () => {
        const paper = g(
          { transform: 'translate(150 66) rotate(16)' },
          rect(-10, -13, 20, 26, 2, P.surface),
          rect(-6, -8, 12, 2, 1, P.line),
          rect(-6, -3, 9, 2, 1, P.line),
          rect(-6, 2, 11, 2, 1, P.line),
        );
        return [paper, sparkles([[56, 80, 4.6], [272, 64, 4, 0.8]]), twinkles([[290, 140, 2], [118, 40, 2]])].join('');
      },
    };
  },

  success: () => {
    const pose = frontal(156, { lift: 14 });
    return {
      blob: 0,
      scene: [
        shadow([156, GROUND + 1], 32, 4),
        shadow([236, GROUND + 1], 26, 4),
        suitcase(236, GROUND, { w: 38, h: 52, color: HUE.mint, ribs: 2, tag: { color: P.accent, heart: P.onAccent } }),
        person({
          skin: 3,
          hair: { style: 'f-long', color: HAIR.dark },
          ...pose,
          top: { color: [P.accent, P.deep], sleeve: 'short' },
          bottom: { kind: 'pants', color: CLOTH.denim },
          shoes: SHOES.white,
          arms: {
            back: { elbow: [128, 62], hand: [118, 42] },
            front: { elbow: [184, 62], hand: [194, 42] },
          },
          legs: {
            back: { knee: [142, 152], ankle: [142, 182] },
            front: { knee: [170, 152], ankle: [172, 182] },
          },
        }),
      ].join(''),
      float: () =>
        K.confetti([
          [70, 60, 'r', HUE.coral[0], 20],
          [96, 34, 'c', HUE.sand[0]],
          [120, 84, 's', P.accent, -20],
          [214, 40, 'r', HUE.sky[0], -30],
          [240, 70, 'c', HUE.rose[0]],
          [262, 44, 's', HUE.mint[0], 30],
          [196, 100, 't', HUE.amber[0], 12],
          [62, 120, 't', P.accent, -10],
          [280, 112, 'r', P.accent, 60],
          [150, 26, 'r', HUE.mint[0], 70],
          [104, 150, 'c', HUE.sky[0]],
          [278, 160, 's', HUE.coral[0], -10],
          [46, 170, 'r', HUE.amber[0], -40],
          [176, 20, 'c', P.accent],
        ]) + sparkles([[230, 120, 4.4], [84, 100, 3.6, 0.8]]),
    };
  },

  no_results: () => ({
    blob: 2,
    scene: [
      shadow([164, GROUND + 1], 96, 5),
      Pr.box(218, GROUND, { w: 58, h: 40, depth: 10, open: true }),
      person({
        skin: 0,
        hair: { style: 'beard', color: HAIR.grey },
        facing: 1,
        head: [130, 80],
        neck: [120, 94],
        hip: [108, 136],
        top: { color: CLOTH.olive, sleeve: 'long' },
        bottom: { kind: 'pants', color: CLOTH.denim },
        shoes: SHOES.tan,
        arms: {
          back: { elbow: [104, 118], hand: [96, 134] },
          front: { elbow: [140, 120], hand: [156, 112] },
        },
        legs: {
          back: { knee: [102, 170], ankle: [98, 203] },
          front: { knee: [118, 169], ankle: [120, 203] },
        },
        held: Pr.magnifier([182, 98], 17, 152),
      }),
    ].join(''),
    float: () => [question([248, 68], 1.2, P.accent), question([204, 44], 0.7, P.deep), sparkles([[60, 76, 4.4, 0.8], [286, 132, 3.6, 0.7]])].join(''),
  }),

  camera: () => {
    const w = 64;
    const h = 120;
    const screen = [
      rect(3, 3, w - 6, h - 6, 10, P.ink, { opacity: 0.92 }),
      circle([w / 2, 50], 22, P.line, { opacity: 0.35 }),
      circle([w / 2, 50], 17, P.surface),
      circle([w / 2, 50], 12.4, P.deep),
      circle([w / 2, 50], 7.6, P.accent),
      circle([w / 2 - 3.4, 46.6], 2.6, '#FFFFFF', { opacity: 0.85 }),
      circle([w / 2, h - 20], 8.6, P.surface),
      circle([w / 2, h - 20], 6.2, P.accent),
    ].join('');
    return {
      blob: 0,
      scene: Pr.phoneInHand(w, h, { skin: 4, sleeve: CLOTH.mustard, content: screen, transform: 'translate(126 40) rotate(-8)', blob: 0 }),
      float: () =>
        [
          g({ transform: 'translate(96 64)' }, line([0, 0], [-10, -8], P.accent, 3), line([-4, 12], [-16, 12], P.accent, 3), line([0, -14], [-4, -24], P.accent, 3)),
          sparkles([[246, 56, 5.4], [80, 150, 4, 0.8], [270, 150, 3.4, 0.7]]),
          twinkles([[200, 28, 2]]),
        ].join(''),
    };
  },

  error: () => {
    const pose = standing(112);
    return {
      blob: 1,
      scene: [
        shadow([150, GROUND + 1], 100, 5),
        Pr.socket([242, 116], 1.1),
        // The cable, from the plug in the hand down and away.
        path('M146 116C138 140 156 170 176 186C196 202 236 200 252 204', 'none', { stroke: P.ink, 'stroke-width': 3.2, 'stroke-linecap': 'round' }),
        person({
          skin: 2,
          hair: { style: 'crop', color: HAIR.black },
          ...pose,
          top: { color: [P.accent, P.deep], sleeve: 'short' },
          bottom: { kind: 'pants', color: CLOTH.denim },
          shoes: SHOES.white,
          arms: {
            back: { elbow: [104, 118], hand: [108, 140] },
            front: { elbow: [134, 122], hand: [150, 110] },
          },
          middle: Pr.plug([162, 110], 0, P.ink),
        }),
      ].join(''),
      float: () =>
        [
          poly([[196, 98], [202, 106], [196, 112], [204, 120]], P.accent, 2.6),
          poly([[188, 126], [196, 132]], P.accent, 2.6),
          poly([[190, 90], [194, 84]], P.accent, 2.6),
          cloud([70, 74], 36, P.surface, { opacity: 0.7 }),
          sparkles([[282, 70, 4, 0.8]]),
        ].join(''),
    };
  },

  snap: () => {
    const pose = standing(104);
    return {
      blob: 2,
      scene: [
        shadow([170, GROUND + 1], 100, 5),
        // A stool with the trainer on it, framed.
        rect(208, 166, 8, 40, 3, Pr.BROWN[1]),
        rect(240, 166, 8, 40, 3, Pr.BROWN[1]),
        rect(212, 184, 32, 4, 2, Pr.BROWN[1]),
        rect(200, 158, 56, 9, 4, Pr.BROWN[0]),
        Pr.sneaker([228, 158], 0.95, HUE.coral),
        Pr.frameCorners(192, 120, 72, 44, P.accent, 10, 3),
        person({
          skin: 1,
          hair: { style: 'curly', color: HAIR.auburn },
          ...pose,
          top: { color: CLOTH.teal, sleeve: 'long' },
          bottom: { kind: 'pants', color: CLOTH.cream },
          shoes: SHOES.dark,
          arms: {
            back: { elbow: [122, 112], hand: [138, 100] },
            front: { elbow: [126, 116], hand: [142, 104] },
          },
          held: phoneBack([144, 96], 6, 1.1),
        }),
      ].join(''),
      float: () =>
        [
          g({ transform: 'translate(168 84)' }, line([0, 0], [10, -6], P.accent, 2.6), line([2, 10], [14, 12], P.accent, 2.6), line([-2, -10], [4, -18], P.accent, 2.6)),
          sparkles([[260, 72, 5], [58, 78, 4, 0.7]]),
          twinkles([[290, 150, 2], [40, 160, 2]]),
        ].join(''),
    };
  },

  settings: () => {
    const pose = standing(118, 1, { lift: 6 });
    return {
      blob: 0,
      scene: [
        shadow([186, GROUND + 1], 108, 5),
        // The shelves.
        rect(184, 60, 7, 146, 3, Pr.BROWN[1]),
        rect(282, 60, 7, 146, 3, Pr.BROWN[1]),
        Pr.plant([270, 100], 0.8),
        Pr.shelf(180, 294, 100),
        Pr.box(222, 148, { w: 30, h: 26, depth: 6, color: [P.accent, P.deep, P.accent] }),
        Pr.box(260, 148, { w: 30, h: 34, depth: 6, label: true }),
        Pr.shelf(180, 294, 148),
        Pr.box(214, 200, { w: 40, h: 30, depth: 6 }),
        rect(244, 176, 34, 24, 4, HUE.sky[0]),
        rect(244, 176, 34, 6, 3, HUE.sky[1]),
        Pr.shelf(180, 294, 200),
        person({
          skin: 3,
          hair: { style: 'ponytail', color: HAIR.dark },
          ...pose,
          top: { color: [P.accent, P.deep], sleeve: 'rolled' },
          bottom: { kind: 'pants', color: CLOTH.denim },
          shoes: SHOES.white,
          arms: {
            back: { elbow: [140, 70], hand: [170, 82] },
            front: { elbow: [144, 74], hand: [174, 90] },
          },
          legs: {
            back: { knee: [114, 164], ankle: [112, 196], tilt: -28 },
            front: { knee: [122, 164], ankle: [124, 196], tilt: -28 },
          },
          middle: Pr.box(190, 96, { w: 34, h: 26, depth: 6, rot: -4 }),
        }),
      ].join(''),
      float: () => [gear([72, 66], 13, P.accent), gear([96, 44], 7.6, P.deep), sparkles([[150, 40, 4, 0.8], [52, 150, 3.6, 0.7]])].join(''),
    };
  },
};
