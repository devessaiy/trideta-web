// Writes public/web/film-music.wav: the music bed for the website film.
// Made entirely in code (no samples, nothing licensed): 100 BPM, one bar = 2.4 s
// = 72 video frames, 20 bars plus a 2 s tail. Scene cuts land on bars 2, 5, 8, 11, 14, 17.
// Usage: node src/web/music.mjs
import fs from 'node:fs';

const SR = 44100;
const BPM = 100;
const BEAT = 60 / BPM;
const BAR = BEAT * 4;
const BARS = 20;
const LEN = BARS * BAR + 2;
const N = Math.ceil(LEN * SR);
const L = new Float32Array(N);
const R = new Float32Array(N);
const send = new Float32Array(N); // reverb send (mono)

const hz = (m) => 440 * 2 ** ((m - 69) / 12);
const CUTS = [2, 5, 8, 11, 14, 17];

// D major: Dmaj9, Bm9, Gmaj9, A6/9 — one chord a bar.
const CHORDS = [
  {root: 38, tones: [62, 66, 69, 73, 76]},
  {root: 35, tones: [59, 62, 66, 69, 73]},
  {root: 31, tones: [59, 62, 66, 67, 71]},
  {root: 33, tones: [61, 64, 66, 69, 71]},
];
const chordAt = (bar) => CHORDS[Math.min(bar, BARS - 1) % 4];

let seed = 7;
const noise = () => {
  seed = (seed * 1103515245 + 12345) & 0x7fffffff;
  return seed / 0x3fffffff - 1;
};

const add = (i, l, r, s = 0) => {
  if (i < 0 || i >= N) return;
  L[i] += l;
  R[i] += r;
  send[i] += s;
};

// ---- pad: soft additive tone, one chord per bar, cross-faded
for (let bar = 0; bar < BARS; bar++) {
  const t0 = bar * BAR;
  const dur = bar === BARS - 1 ? BAR + 2 : BAR + 0.5;
  const level = bar < 2 ? 0.05 + bar * 0.02 : bar >= 17 ? 0.08 : 0.075;
  for (const [k, m] of chordAt(bar).tones.entries()) {
    const f = hz(m);
    const pan = (k / 4 - 0.5) * 0.8;
    const i0 = Math.floor(t0 * SR);
    const n = Math.floor(dur * SR);
    for (let j = 0; j < n; j++) {
      const t = j / SR;
      const env = Math.min(1, t / 0.45) * Math.min(1, (dur - t) / 0.6);
      const trem = 0.85 + 0.15 * Math.sin(2 * Math.PI * 0.25 * (t0 + t) + k);
      let v = 0;
      for (let h = 1; h <= 5; h++) v += Math.sin(2 * Math.PI * f * h * t * (1 + (h - 1) * 0.0007)) / h ** 1.7;
      v *= env * trem * level * 0.32;
      add(i0 + j, v * (1 - pan), v * (1 + pan), v * 0.6);
    }
  }
}

// ---- arpeggio: 16th-note plucks over the chord, from bar 1
const ARP = [0, 2, 1, 3, 2, 4, 3, 1];
const pluck = (t0, m, level, pan) => {
  const f = hz(m);
  const i0 = Math.floor(t0 * SR);
  const n = Math.floor(0.7 * SR);
  for (let j = 0; j < n; j++) {
    const t = j / SR;
    const env = Math.exp(-t / 0.13) * Math.min(1, t / 0.003);
    const v = (Math.sin(2 * Math.PI * f * t) + 0.35 * Math.sin(4 * Math.PI * f * t) * Math.exp(-t / 0.05)) * env * level;
    add(i0 + j, v * (1 - pan), v * (1 + pan), v * 0.5);
    // ping-pong echo, 3/16 note later
    const d = Math.floor(BEAT * 0.75 * SR);
    add(i0 + j + d, v * 0.32 * (1 + pan), v * 0.32 * (1 - pan), 0);
    add(i0 + j + 2 * d, v * 0.12 * (1 - pan), v * 0.12 * (1 + pan), 0);
  }
};
for (let bar = 1; bar < BARS - 1; bar++) {
  const level = bar < 2 ? 0.05 : bar < 8 ? 0.075 : 0.09;
  const tones = chordAt(bar).tones;
  for (let s = 0; s < 16; s++) {
    if (bar < 2 && s % 2) continue;
    const step = ARP[s % 8];
    const oct = s >= 8 && bar >= 8 ? 12 : 0;
    pluck(bar * BAR + s * (BEAT / 4), tones[step] + oct, level * (s % 4 === 0 ? 1 : 0.7), Math.sin(s * 0.9) * 0.5);
  }
}

// ---- drums
const kick = (t0, level) => {
  const i0 = Math.floor(t0 * SR);
  let ph = 0;
  for (let j = 0; j < 0.45 * SR; j++) {
    const t = j / SR;
    const f = 45 + 85 * Math.exp(-t / 0.035);
    ph += (2 * Math.PI * f) / SR;
    const v = Math.sin(ph) * Math.exp(-t / 0.22) * level;
    add(i0 + j, v, v);
  }
};
const hat = (t0, level) => {
  const i0 = Math.floor(t0 * SR);
  let prev = 0;
  for (let j = 0; j < 0.06 * SR; j++) {
    const x = noise();
    const v = (x - prev) * Math.exp(-j / SR / 0.018) * level;
    prev = x;
    add(i0 + j, v * 0.8, v);
  }
};
const clap = (t0, level) => {
  const i0 = Math.floor(t0 * SR);
  let lp = 0;
  let prev = 0;
  for (let j = 0; j < 0.25 * SR; j++) {
    const t = j / SR;
    lp += (noise() - lp) * 0.35;
    const bp = lp - prev;
    prev = lp;
    const burst = t < 0.03 ? 0.6 + 0.4 * Math.sin(t * 900) : 1;
    const v = bp * Math.exp(-t / 0.09) * burst * level;
    add(i0 + j, v, v, v * 0.8);
  }
};
for (let bar = 2; bar < 19; bar++) {
  for (let b = 0; b < 4; b++) {
    const t = bar * BAR + b * BEAT;
    if (b === 0 || b === 2 || (bar >= 14 && b === 3 && bar % 2)) kick(t, bar < 8 ? 0.42 : 0.5);
    if (bar >= 8 && (b === 1 || b === 3)) clap(t, 0.55);
    if (bar >= 8) {
      hat(t + BEAT / 2, 0.16);
      if (bar >= 14) hat(t, 0.07);
    }
  }
}

// ---- sub bass on each beat, from bar 2
for (let bar = 2; bar < BARS; bar++) {
  const f = hz(chordAt(bar).root + 12);
  const beats = bar === BARS - 1 ? 1 : 4;
  for (let b = 0; b < beats; b++) {
    const t0 = bar * BAR + b * BEAT;
    const dur = bar === BARS - 1 ? 2.6 : BEAT * 0.9;
    const i0 = Math.floor(t0 * SR);
    for (let j = 0; j < dur * SR; j++) {
      const t = j / SR;
      const env = Math.min(1, t / 0.01) * Math.min(1, (dur - t) / 0.08) * (b % 2 ? 0.7 : 1);
      const v = (Math.sin(2 * Math.PI * f * t) + 0.2 * Math.sin(4 * Math.PI * f * t)) * env * 0.2;
      add(i0 + j, v, v);
    }
  }
}

// ---- risers into each scene cut, and a soft boom on it
for (const c of CUTS) {
  const tc = c * BAR;
  const len = BEAT * 2;
  const i0 = Math.floor((tc - len) * SR);
  let lp = 0;
  for (let j = 0; j < len * SR; j++) {
    const p = j / (len * SR);
    lp += (noise() - lp) * (0.02 + p * 0.5);
    const v = lp * p ** 2.2 * 0.22;
    add(i0 + j, v * (1 - p * 0.6), v * (0.4 + p * 0.6), v);
  }
  const b0 = Math.floor(tc * SR);
  for (let j = 0; j < 1.2 * SR; j++) {
    const t = j / SR;
    const v = Math.sin(2 * Math.PI * (38 + 20 * Math.exp(-t / 0.08)) * t) * Math.exp(-t / 0.5) * 0.28;
    add(b0 + j, v, v, v * 0.4);
  }
}

// ---- reverb on the send: 4 combs + 2 all-passes (Schroeder)
const comb = (input, delay, fb) => {
  const out = new Float32Array(N);
  const buf = new Float32Array(delay);
  let k = 0;
  let damp = 0;
  for (let i = 0; i < N; i++) {
    const y = buf[k];
    damp = y * 0.6 + damp * 0.4;
    buf[k] = input[i] + damp * fb;
    out[i] = y;
    k = (k + 1) % delay;
  }
  return out;
};
const allpass = (input, delay, g) => {
  const out = new Float32Array(N);
  const buf = new Float32Array(delay);
  let k = 0;
  for (let i = 0; i < N; i++) {
    const b = buf[k];
    const y = -input[i] + b;
    buf[k] = input[i] + b * g;
    out[i] = y;
    k = (k + 1) % delay;
  }
  return out;
};
const wet = (delays) => {
  const sum = new Float32Array(N);
  for (const d of delays) {
    const c = comb(send, d, 0.84);
    for (let i = 0; i < N; i++) sum[i] += c[i] * 0.25;
  }
  return allpass(allpass(sum, 556, 0.5), 225, 0.5);
};
const wl = wet([1557, 1617, 1491, 1422]);
const wr = wet([1580, 1640, 1514, 1445]);
for (let i = 0; i < N; i++) {
  L[i] += wl[i] * 0.55;
  R[i] += wr[i] * 0.55;
}

// ---- master: fade in/out, soft clip, normalise to -1 dBFS
let peak = 0;
for (let i = 0; i < N; i++) {
  const t = i / SR;
  const fade = Math.min(1, t / 0.8) * Math.min(1, (LEN - t) / 1.6);
  L[i] = Math.tanh(L[i] * 1.4 * fade);
  R[i] = Math.tanh(R[i] * 1.4 * fade);
  peak = Math.max(peak, Math.abs(L[i]), Math.abs(R[i]));
}
const gain = 0.89 / peak;

const data = Buffer.alloc(N * 4);
for (let i = 0; i < N; i++) {
  data.writeInt16LE(Math.round(Math.max(-1, Math.min(1, L[i] * gain)) * 32767), i * 4);
  data.writeInt16LE(Math.round(Math.max(-1, Math.min(1, R[i] * gain)) * 32767), i * 4 + 2);
}
const head = Buffer.alloc(44);
head.write('RIFF', 0);
head.writeUInt32LE(36 + data.length, 4);
head.write('WAVEfmt ', 8);
head.writeUInt32LE(16, 16);
head.writeUInt16LE(1, 20);
head.writeUInt16LE(2, 22);
head.writeUInt32LE(SR, 24);
head.writeUInt32LE(SR * 4, 28);
head.writeUInt16LE(4, 32);
head.writeUInt16LE(16, 34);
head.write('data', 36);
head.writeUInt32LE(data.length, 40);
fs.mkdirSync('public/web', {recursive: true});
fs.writeFileSync('public/web/film-music.wav', Buffer.concat([head, data]));
console.log(`public/web/film-music.wav  ${LEN.toFixed(1)} s, peak gain ${gain.toFixed(2)}`);
