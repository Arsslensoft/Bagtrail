// Mirrors IllPalette.resolve in lib/ui/illustrations/illustration.dart (and
// the tokens in lib/ui/theme/tokens.dart), so previews show what the app
// paints. Keep the two in step.
const ON_ACCENT = { violet: ['#140F2A', '#FFFFFF'], teal: ['#03191C', '#FFFFFF'], pink: ['#2A0919', '#FFFFFF'], lime: ['#151E04', '#FFFFFF'], graphite: ['#0B0D10', '#FFFFFF'], blue: ['#061426', '#FFFFFF'] };
const ACCENTS = {
  violet: { dark: ['#B9A6FF', '#9C86F0'], light: ['#6747E0', '#4A2DB8'] },
  teal: { dark: ['#6FD8E3', '#4CC2CF'], light: ['#087380', '#055660'] },
  pink: { dark: ['#FF9DCA', '#F07CB2'], light: ['#C2276F', '#8F1B52'] },
  lime: { dark: ['#C3E57B', '#A8CF58'], light: ['#4D6B0A', '#374E06'] },
  graphite: { dark: ['#E4E7EC', '#C5CAD2'], light: ['#20242C', '#14171C'] },
  blue: { dark: ['#8EC1FF', '#6CA8F2'], light: ['#1F64C8', '#164A96'] },
};

const hex = (h) => [1, 3, 5].map((i) => parseInt(h.slice(i, i + 2), 16));
const toHex = (c) => '#' + c.map((v) => Math.round(Math.max(0, Math.min(255, v))).toString(16).padStart(2, '0')).join('').toUpperCase();
const blend = (fg, bg, a) => toHex(hex(fg).map((v, i) => v * a + hex(bg)[i] * (1 - a)));

const PLACEHOLDERS = {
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

function resolve(dark, accentName) {
  const [accent, deep] = ACCENTS[accentName][dark ? 'dark' : 'light'];
  const surface = dark ? '#111318' : '#FFFFFF';
  return dark
    ? {
        accent,
        deep,
        soft: blend(accent, surface, 0.26),
        surface: '#C9CED6',
        surface2: '#A3A9B5',
        line: '#6F7682',
        ink: '#0E1014',
        bg: '#08090C',
        onAccent: ON_ACCENT[accentName][0],
      }
    : {
        accent,
        deep,
        soft: blend(accent, surface, 0.2),
        surface: '#FFFFFF',
        surface2: '#E1E4EA',
        line: '#C9CDD8',
        ink: '#262A35',
        bg: '#F2F3F6',
        onAccent: ON_ACCENT[accentName][1],
      };
}

function apply(svg, dark, accentName) {
  const c = resolve(dark, accentName);
  const map = Object.fromEntries(Object.entries(PLACEHOLDERS).map(([k, v]) => [v.toUpperCase(), c[k]]));
  const re = new RegExp(Object.values(PLACEHOLDERS).join('|'), 'gi');
  return svg.replace(re, (m) => map[m.toUpperCase()]);
}

module.exports = { resolve, apply, ACCENTS, PLACEHOLDERS, blend };
