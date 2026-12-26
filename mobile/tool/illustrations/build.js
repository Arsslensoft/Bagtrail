// Draws every scene into assets/illustrations/<file>.svg and <file>.float.svg.
//
//   node build.js              every scene
//   node build.js scan arrival just these
//
// The scenes are in scenes.js, the people and props in kit.js and props.js.
// Colours that follow the theme are the placeholders in kit.js `P`, which
// IllPalette in lib/ui/illustrations/illustration.dart swaps at runtime.
const fs = require('fs');
const path = require('path');
const K = require('./kit');
const scenes = require('./scenes');

const OUT = path.join(__dirname, '../../assets/illustrations');
const VIEW = 'viewBox="0 0 320 240"';

/** The soft shape behind every scene, fading a little at its edge. */
const backdrop = (variant = 0) => {
  const fill = K.radial([[0, K.P.soft], [0.72, K.P.soft], [1, K.P.soft, 0.55]], { cx: 0.5, cy: 0.46, r: 0.62 });
  return K.path(K.BLOBS[variant % K.BLOBS.length], fill);
};

/** One tag per line, indented by nesting, so the files read and diff well. */
function pretty(svg) {
  let depth = 0;
  const lines = [];
  for (const tag of svg.match(/<[^>]+>/g)) {
    if (tag.startsWith('</')) depth--;
    lines.push('  '.repeat(depth) + tag);
    if (!tag.startsWith('</') && !tag.endsWith('/>') && !tag.startsWith('<!--')) depth++;
  }
  return lines.join('\n') + '\n';
}

const svgFile = (body, defs) =>
  pretty(`<svg xmlns="http://www.w3.org/2000/svg" ${VIEW}>${defs.length ? `<defs>${defs.join('')}</defs>` : ''}${body}</svg>`);

// Fixed colours must never equal a placeholder, or the theme would repaint them.
const placeholders = new Set(Object.values(K.P).map((c) => c.toUpperCase()));
const sources = ['kit.js', 'props.js', 'scenes.js'].map((name) => fs.readFileSync(path.join(__dirname, name), 'utf8'));
sources[0] = sources[0].replace(/const P = \{[^}]*\};/, '');
for (const colour of sources.join('').match(/#[0-9A-Fa-f]{6}(?![0-9A-Fa-f])/g)) {
  if (placeholders.has(colour.toUpperCase())) throw new Error(`${colour} is a placeholder`);
}

const only = process.argv.slice(2);
for (const [file, draw] of Object.entries(scenes)) {
  if (only.length && !only.includes(file)) continue;
  K.ids.reset();
  K.takeDefs();
  const { scene, float, blob = 0 } = draw();
  const back = backdrop(blob);
  const main = svgFile(`<g id="backdrop">${back}</g><g id="scene">${scene}</g>`, K.takeDefs());
  fs.writeFileSync(path.join(OUT, `${file}.svg`), main);
  const floatPath = path.join(OUT, `${file}.float.svg`);
  if (float) {
    const layer = float();
    fs.writeFileSync(floatPath, svgFile(layer, K.takeDefs()));
  } else if (fs.existsSync(floatPath)) {
    fs.unlinkSync(floatPath);
  }
  console.log(file, main.length, 'bytes');
}
