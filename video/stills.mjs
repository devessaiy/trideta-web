// Bundles once, then renders the given frames to out/stills/f<frame>.png.
// Usage: node stills.mjs 420 900 1300
import path from 'node:path';
import fs from 'node:fs';
import {bundle} from '@remotion/bundler';
import {renderStill, selectComposition} from '@remotion/renderer';

const frames = process.argv.slice(2).map(Number);
const browserExecutable = 'C:/Program Files/Google/Chrome/Application/chrome.exe';
const serveUrl = await bundle({entryPoint: path.resolve('src/index.ts')});
const composition = await selectComposition({serveUrl, id: (process.env.TUT ?? 'teacher-scores') + (process.env.SMALL ? '' : '-hd'), browserExecutable});
fs.mkdirSync('out/stills', {recursive: true});
for (const frame of frames) {
  await renderStill({composition, serveUrl, frame, output: `out/stills/f${frame}.png`, browserExecutable, scale: 0.5});
  console.log('done', frame);
}
