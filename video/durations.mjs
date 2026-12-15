// Reads each voice clip's length and writes src/tutorials/<id>/durations.json
// (frames at 30 fps). Usage: node durations.mjs teacher-scores
import fs from 'node:fs';

const id = process.argv[2];
if (!id) throw new Error('Usage: node durations.mjs <tutorial-id>');
const dir = `src/tutorials/${id}`;
const script = JSON.parse(fs.readFileSync(`${dir}/script.json`, 'utf8'));
const fps = 30;
const out = {};
for (const {id: line} of script) {
  const buf = fs.readFileSync(`public/voice/${id}/${line}.wav`);
  let off = 12;
  let bytes = 0;
  let rate = 44100;
  let channels = 1;
  let bits = 16;
  while (off < buf.length) {
    const tag = buf.toString('ascii', off, off + 4);
    const size = buf.readUInt32LE(off + 4);
    if (tag === 'fmt ') {
      channels = buf.readUInt16LE(off + 10);
      rate = buf.readUInt32LE(off + 12);
      bits = buf.readUInt16LE(off + 22);
    }
    if (tag === 'data') {
      bytes = size;
      break;
    }
    off += 8 + size;
  }
  const seconds = bytes / (rate * channels * (bits / 8));
  out[line] = {seconds: Number(seconds.toFixed(2)), frames: Math.ceil(seconds * fps)};
}
fs.writeFileSync(`${dir}/durations.json`, JSON.stringify(out, null, 2));
const total = Object.values(out).reduce((a, x) => a + x.seconds, 0);
console.log(id, Object.keys(out).length, 'clips,', total.toFixed(1), 's of voice');
