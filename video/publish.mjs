// Prepares out/release/: each rendered video under its versioned name
// (<id>-v<version>.mp4) plus tutorials.json, the list the app reads.
// Then upload with:  gh release upload tutorials out/release/* --clobber
import fs from 'node:fs';
import {execFileSync} from 'node:child_process';

const probe = 'node_modules/@remotion/compositor-win32-x64-msvc/ffprobe.exe';
const {videos} = JSON.parse(fs.readFileSync('catalog.json', 'utf8'));
fs.rmSync('out/release', {recursive: true, force: true});
fs.mkdirSync('out/release', {recursive: true});
const list = [];
for (const v of videos) {
  const src = `out/720/${v.id}.mp4`;
  if (!fs.existsSync(src)) {
    console.log('skip (not rendered):', v.id);
    continue;
  }
  const file = `${v.id}-v${v.version}.mp4`;
  fs.copyFileSync(src, `out/release/${file}`);
  const seconds = Math.round(Number(execFileSync(probe, ['-v', 'error', '-show_entries', 'format=duration', '-of', 'csv=p=0', src]).toString().trim()));
  const bytes = fs.statSync(src).size;
  list.push({id: v.id, role: v.role, title: v.title, summary: v.summary, seconds, bytes, file});
  console.log(file, seconds + 's', (bytes / 1e6).toFixed(1) + ' MB');
}
fs.writeFileSync('out/release/tutorials.json', JSON.stringify({version: 1, videos: list}, null, 2));
console.log('out/release/tutorials.json:', list.length, 'videos');
