// From the repository root, with no changes to project dependencies:
// npm exec --yes --package=@resvg/resvg-js@2.6.2 -- node tool/generate_launcher_icons.cjs
const fs = require('node:fs');
const path = require('node:path');
const { Resvg } = require(require.resolve('@resvg/resvg-js', {
  paths: process.env.PATH.split(path.delimiter),
}));

const root = path.resolve(__dirname, '..');
const res = path.join(root, 'android/app/src/main/res');
const background = fs.readFileSync(path.join(res, 'values/ic_launcher_background.xml'), 'utf8')
  .match(/<color name="ic_launcher_background">(#[\da-f]+)<\/color>/i)[1];

function write(folder, name, data) {
  fs.mkdirSync(path.join(res, folder), { recursive: true });
  fs.writeFileSync(path.join(res, folder, name), data);
}

for (const file of fs.readdirSync(path.join(root, 'assets/images/icon'))) {
  if (!/^launcher_\d\d[abc]\.svg$/.test(file)) continue;
  const svg = fs.readFileSync(path.join(root, 'assets/images/icon', file), 'utf8');
  const icon = 'ic_' + path.basename(file, '.svg');
  const foreground = new Resvg(svg).render();
  if (foreground.width !== 432 || foreground.height !== 432) {
    throw new Error(`Expected a 108dp foreground at xxxhdpi in ${file}`);
  }
  write('drawable-xxxhdpi', `${icon}_foreground.png`, foreground.asPng());
  write('mipmap-anydpi-v26', `${icon}.xml`, `<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@color/ic_launcher_background" />
    <foreground android:drawable="@drawable/${icon}_foreground" />
    <monochrome android:drawable="@drawable/ic_launcher_monochrome" />
</adaptive-icon>
`);

  // Android 7 scales the 48dp bitmap. Crop to the adaptive icon's central 72dp.
  const legacy = `<svg xmlns="http://www.w3.org/2000/svg" width="192" height="192" viewBox="72 72 288 288">
    <rect x="72" y="72" width="288" height="288" rx="${288 * 0.235}" fill="${background}"/>
    ${svg}
  </svg>`;
  write('mipmap-xxxhdpi', `${icon}.png`, new Resvg(legacy).render().asPng());
}
