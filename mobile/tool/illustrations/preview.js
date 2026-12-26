// Renders scenes after the palette swap, on the app's dark and light
// backgrounds, into one PNG, with Playwright's Chromium. Playwright is not a
// dependency of this folder: `npm i --no-save playwright` here first.
//
//   node preview.js sheet.png                      every scene, four themes
//   node preview.js sheet.png --cell 480 scan      one scene, bigger
//   node preview.js sheet.png --themes dark:pink,light:lime --no-float
//   node preview.js sheet.png --themes light:violet --cols 4   a contact sheet
//
// Themes are scheme:accent, accents as in theme.js.
const fs = require('fs');
const path = require('path');
const { chromium } = require('playwright');
const { apply, resolve } = require('./theme');

const DIR = path.join(__dirname, '../../assets/illustrations');
const args = process.argv.slice(2);
const outFile = args.shift();
let cell = 320;
let themes = ['dark:violet', 'light:violet', 'dark:teal', 'light:teal'];
let float = true;
let columns = 0;
const files = [];
for (let i = 0; i < args.length; i++) {
  if (args[i] === '--cell') cell = Number(args[++i]);
  else if (args[i] === '--themes') themes = args[++i].split(',');
  else if (args[i] === '--no-float') float = false;
  else if (args[i] === '--cols') columns = Number(args[++i]);
  else files.push(args[i]);
}
const names = files.length
  ? files
  : fs
      .readdirSync(DIR)
      .filter((f) => f.endsWith('.svg') && !f.endsWith('.float.svg'))
      .map((f) => f.replace('.svg', ''))
      .sort();

const cells = [];
for (const name of names) {
  const main = fs.readFileSync(path.join(DIR, `${name}.svg`), 'utf8');
  const floatPath = path.join(DIR, `${name}.float.svg`);
  const fl = float && fs.existsSync(floatPath) ? fs.readFileSync(floatPath, 'utf8') : null;
  for (const t of themes) {
    const [scheme, accent] = t.split(':');
    const dark = scheme === 'dark';
    const c = resolve(dark, accent);
    const img = (svg) => `<img src="data:image/svg+xml;base64,${Buffer.from(apply(svg, dark, accent)).toString('base64')}">`;
    cells.push(`<div class="cell" style="background:${c.bg}">${img(main)}${fl ? img(fl) : ''}<span style="color:${dark ? '#8A919D' : '#5C6470'}">${name} · ${t}</span></div>`);
  }
}
const cols = columns || themes.length;
const html = `<!doctype html><html><head><style>
body{margin:0;background:#444;display:grid;grid-template-columns:repeat(${cols},${cell}px);gap:2px}
.cell{position:relative;width:${cell}px;height:${cell * 0.75}px}
.cell img{position:absolute;inset:0;width:100%;height:100%}
.cell span{position:absolute;left:6px;bottom:4px;font:10px monospace}
</style></head><body>${cells.join('')}</body></html>`;

(async () => {
  const browser = await chromium.launch();
  const page = await browser.newPage({ viewport: { width: cols * (cell + 2), height: 100 }, deviceScaleFactor: Number(process.env.DPR || 2) });
  await page.setContent(html);
  await page.waitForTimeout(150);
  await page.screenshot({ path: outFile, fullPage: true });
  await browser.close();
  console.log('wrote', outFile, names.length, 'scenes');
})();
