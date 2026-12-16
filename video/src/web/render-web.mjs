// Renders the website assets into out/web/:
//   node src/web/render-web.mjs shots         -> shots/<id>.png (phone screens, transparent, 2x)
//   node src/web/render-web.mjs film 100 400  -> film-f<frame>.png (check frames of the film)
//   node src/web/render-web.mjs video          -> trideta-film.mp4 (H.264 + AAC, 1280x720) and its poster
// Run  node src/web/music.mjs  first: it writes public/web/film-music.wav (generated, not committed).
// MP4 rather than WebM: Chrome hit a decode error on the VP9 render.
import path from 'node:path';
import fs from 'node:fs';
import {bundle} from '@remotion/bundler';
import {getCompositions, renderMedia, renderStill as rawStill} from '@remotion/renderer';

const renderStill = async (o) => {
  for (let t = 1; ; t++) {
    try {
      return await rawStill(o);
    } catch (e) {
      if (t >= 3) throw e;
      console.log('retry', o.output, e.message.slice(0, 60));
    }
  }
};

const [what, ...frames] = process.argv.slice(2);
const browserExecutable = 'C:/Program Files/Google/Chrome/Application/chrome.exe';
const serveUrl = await bundle({entryPoint: path.resolve('src/index.ts')});
const comps = await getCompositions(serveUrl, {browserExecutable, port: 3917});
fs.mkdirSync('out/web/shots', {recursive: true});
if (what === 'shots') {
  for (const c of comps.filter((c) => c.id.startsWith('web-shot-'))) {
    const out = `out/web/shots/${c.id.slice(9)}.png`;
    if (fs.existsSync(out) && !process.env.FORCE) continue;
    await renderStill({composition: c, serveUrl, output: out, browserExecutable, port: 3917, scale: 2, imageFormat: 'png'});
    console.log('done', out);
  }
} else if (what === 'video') {
  const film = comps.find((c) => c.id === 'web-film');
  await renderMedia({composition: film, serveUrl, codec: 'h264', audioCodec: 'aac', crf: 23, scale: 2 / 3, outputLocation: 'out/web/trideta-film.mp4', browserExecutable, port: 3917, concurrency: 4,
    onProgress: ({progress}) => { if (Math.round(progress * 100) % 10 === 0) console.log('progress', Math.round(progress * 100)); }});
  await renderStill({composition: film, serveUrl, frame: 1440, output: 'out/web/trideta-film.jpg', browserExecutable, port: 3917, scale: 2 / 3, imageFormat: 'jpeg', jpegQuality: 82});
  console.log('done video');
} else {
  const film = comps.find((c) => c.id === 'web-film');
  for (const f of frames.map(Number)) {
    await renderStill({composition: film, serveUrl, frame: f, output: `out/web/film-f${f}.png`, browserExecutable, port: 3917, scale: 0.5});
    console.log('done', f);
  }
}
