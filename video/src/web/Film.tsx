// "Trideta" film for the Skynex website: 1920 x 1080, 30 fps, music only (no voice).
// Scenes change on the bar lines of public/web/film-music.wav (100 BPM, one bar = 72 frames),
// which src/web/music.mjs writes.
import React from 'react';
import {AbsoluteFill, Audio, Img, Sequence, interpolate, spring, staticFile, useCurrentFrame, useVideoConfig} from 'remotion';
import {POPPINS, ROBOTO, ramp} from '../ui';
import {FRAME_H, FRAME_W, PhoneFrame, SHOTS, ShotId} from './screens';
import {BroadsheetScreen} from '../admin-screens';

export const BAR = 72;
export const FILM_FRAMES = BAR * 20 + 60; // 20 bars + the last chord ringing out

const GREEN = '#2FBF0B';
const LIME = '#7BE35A';
const INK = '#0B0B0C';
const PASTELS = ['#E6FFFA', '#FFF7E1', '#EEF2FF', '#FBEEFF'];

const useIn = (delay = 0, damping = 16) => {
  const f = useCurrentFrame();
  const {fps} = useVideoConfig();
  return spring({frame: f - delay, fps, config: {damping, stiffness: 90, mass: 0.9}});
};
/** 1 while the scene is on, easing to 0 over its last 14 frames. */
const useOut = (len: number) => 1 - ramp(useCurrentFrame(), len - 14, len);

const Backdrop: React.FC = () => {
  const f = useCurrentFrame();
  const glow = (x: number, y: number, r: number, c: string, sp: number, o: number) => (
    <div
      style={{
        position: 'absolute',
        left: x + Math.sin(f / sp) * 60,
        top: y + Math.cos(f / sp) * 50,
        width: r,
        height: r,
        borderRadius: '50%',
        background: c,
        opacity: o,
        filter: 'blur(120px)',
      }}
    />
  );
  return (
    <AbsoluteFill style={{background: INK, overflow: 'hidden'}}>
      {glow(1100, 140, 760, GREEN, 70, 0.28)}
      {glow(-200, 520, 720, '#4F5BD5', 90, 0.18)}
      {glow(560, 760, 620, '#B45CE0', 110, 0.12)}
      <AbsoluteFill
        style={{
          backgroundImage: 'linear-gradient(rgba(255,255,255,.045) 1px, transparent 1px), linear-gradient(90deg, rgba(255,255,255,.045) 1px, transparent 1px)',
          backgroundSize: '96px 96px',
          maskImage: 'radial-gradient(ellipse at center, #000 30%, transparent 75%)',
          WebkitMaskImage: 'radial-gradient(ellipse at center, #000 30%, transparent 75%)',
        }}
      />
    </AbsoluteFill>
  );
};

/** A phone placed by its centre, with a gentle float. */
const Phone: React.FC<{
  shot?: ShotId;
  children?: React.ReactNode;
  x: number;
  y: number;
  scale?: number;
  rot?: number;
  a: number;
  from?: [number, number];
  seed?: number;
}> = ({shot, children, x, y, scale = 1, rot = 0, a, from = [0, 220], seed = 0}) => {
  const f = useCurrentFrame();
  const Screen = shot ? SHOTS[shot] : null;
  const float = Math.sin((f + seed * 40) / 34) * 8;
  return (
    <div
      style={{
        position: 'absolute',
        left: x - FRAME_W / 2,
        top: y - FRAME_H / 2,
        width: FRAME_W,
        height: FRAME_H,
        opacity: Math.min(1, a * 1.4),
        transform: `translate(${(1 - a) * from[0]}px, ${(1 - a) * from[1] + float}px) rotate(${rot * a}deg) scale(${scale * (0.92 + 0.08 * a)})`,
        filter: 'drop-shadow(0 40px 60px rgba(0,0,0,.5))',
      }}
    >
      <PhoneFrame shadow={false}>{Screen ? <Screen /> : children}</PhoneFrame>
    </div>
  );
};

/** Headline block on the left: kicker, title (with one green phrase), line. */
const Words: React.FC<{kicker: string; title: [string, string, string?]; line: string; len: number; x?: number}> = ({kicker, title, line, len, x = 150}) => {
  const k = useIn(4);
  const t1 = useIn(8);
  const t2 = useIn(14);
  const l = useIn(24);
  const out = useOut(len);
  const lift = (v: number) => ({opacity: v * out, transform: `translateY(${(1 - v) * 40 - (1 - out) * 30}px)`});
  return (
    <div style={{position: 'absolute', left: x, top: 0, bottom: 0, width: 760, display: 'flex', flexDirection: 'column', justifyContent: 'center'}}>
      <div style={{...lift(k), display: 'flex', alignItems: 'center', gap: 16, fontFamily: ROBOTO, fontWeight: 700, fontSize: 24, letterSpacing: 5, color: '#9AA0A6', textTransform: 'uppercase'}}>
        <span style={{width: 44, height: 2, background: GREEN, display: 'inline-block'}} />
        {kicker}
      </div>
      <div style={{fontFamily: POPPINS, fontWeight: 600, fontSize: 92, lineHeight: 1.04, letterSpacing: -3, color: '#fff', marginTop: 28}}>
        <div style={lift(t1)}>{title[0]}</div>
        <div style={lift(t2)}>
          <span style={{background: `linear-gradient(90deg, ${LIME}, ${GREEN})`, WebkitBackgroundClip: 'text', color: 'transparent'}}>{title[1]}</span>
          {title[2] ?? ''}
        </div>
      </div>
      <div style={{...lift(l), fontFamily: ROBOTO, fontSize: 32, lineHeight: 1.45, color: '#B8BCC2', marginTop: 30, maxWidth: 640}}>{line}</div>
    </div>
  );
};

/** A small floating notification card. */
const Toast: React.FC<{x: number; y: number; at: number; until: number; icon: string; title: string; sub: string; tint?: string}> = ({x, y, at, until, icon, title, sub, tint = PASTELS[0]}) => {
  const f = useCurrentFrame();
  const a = useIn(at, 14) * (1 - ramp(f, until, until + 10));
  if (a <= 0.001) return null;
  return (
    <div
      style={{
        position: 'absolute',
        left: x,
        top: y,
        opacity: a,
        transform: `translateY(${(1 - a) * 30}px) scale(${0.9 + 0.1 * a})`,
        display: 'flex',
        alignItems: 'center',
        gap: 18,
        padding: '20px 28px 20px 20px',
        background: 'rgba(22,23,26,.92)',
        border: '1px solid rgba(255,255,255,.1)',
        borderRadius: 26,
        boxShadow: '0 24px 60px rgba(0,0,0,.45)',
        fontFamily: ROBOTO,
      }}
    >
      <div style={{width: 58, height: 58, borderRadius: 18, background: tint, display: 'flex', alignItems: 'center', justifyContent: 'center', fontSize: 30}}>{icon}</div>
      <div>
        <div style={{color: '#fff', fontWeight: 600, fontSize: 26}}>{title}</div>
        <div style={{color: '#9AA0A6', fontSize: 21, marginTop: 4}}>{sub}</div>
      </div>
    </div>
  );
};

// ---------------- scenes ----------------

const Opening: React.FC<{len: number}> = ({len}) => {
  const f = useCurrentFrame();
  const mark = useIn(6, 12);
  const word = useIn(22);
  const tag = useIn(40);
  const out = useOut(len);
  const ring = ramp(f, 6, 60);
  return (
    <AbsoluteFill style={{alignItems: 'center', justifyContent: 'center', opacity: out}}>
      <div
        style={{
          position: 'absolute',
          width: 260 + ring * 900,
          height: 260 + ring * 900,
          borderRadius: '50%',
          border: `2px solid ${GREEN}`,
          opacity: (1 - ring) * 0.6,
        }}
      />
      <div style={{display: 'flex', alignItems: 'center', gap: 40, transform: `scale(${1 + (1 - out) * 0.06})`}}>
        <div style={{width: 190, height: 190, borderRadius: 52, background: '#fff', display: 'flex', alignItems: 'center', justifyContent: 'center', transform: `scale(${mark}) rotate(${(1 - mark) * -30}deg)`, boxShadow: `0 0 120px ${GREEN}55`}}>
          <Img src={staticFile('web/mark.png')} style={{width: 150, height: 150}} />
        </div>
        <div>
          <div style={{fontFamily: POPPINS, fontWeight: 700, fontSize: 168, letterSpacing: -6, color: '#fff', lineHeight: 1, opacity: word, transform: `translateX(${(1 - word) * -40}px)`}}>
            Trideta
          </div>
          <div style={{fontFamily: ROBOTO, fontSize: 38, color: '#B8BCC2', marginTop: 14, opacity: tag, transform: `translateY(${(1 - tag) * 20}px)`}}>
            School management made simple
          </div>
        </div>
      </div>
    </AbsoluteFill>
  );
};

const Results: React.FC<{len: number}> = ({len}) => {
  const f = useCurrentFrame();
  const a = useIn(10) * useOut(len);
  const published = f >= 96;
  return (
    <AbsoluteFill>
      <Words len={len} kicker="Results" title={['Results in', 'minutes,', ' not weeks.']} line="Scores in, then one tap works out every total, average and position, and publishes the class." />
      <Phone x={1390} y={560} scale={1.08} rot={-3} a={a} from={[260, 60]}>
        <BroadsheetScreen picked published={published} />
      </Phone>
      <Toast x={1040} y={780} at={104} until={len - 24} icon="✅" title="Results published" sub="BASIC 2 · 30 report cards" />
    </AbsoluteFill>
  );
};

const Parents: React.FC<{len: number}> = ({len}) => {
  const out = useOut(len);
  const back = useIn(8) * out;
  const front = useIn(20) * out;
  return (
    <AbsoluteFill>
      <Words len={len} kicker="Parents" title={['Report cards in', "every parent's", ' pocket.']} line="Grades, attendance and the full report card, the moment the school publishes." />
      <Phone shot="parent-home" x={1250} y={560} scale={0.94} rot={-8} a={back} from={[200, 120]} seed={1} />
      <Phone shot="results" x={1560} y={600} scale={1.02} rot={4} a={front} from={[300, 160]} seed={2} />
    </AbsoluteFill>
  );
};

const Fees: React.FC<{len: number}> = ({len}) => {
  const out = useOut(len);
  const back = useIn(8) * out;
  const front = useIn(20) * out;
  return (
    <AbsoluteFill>
      <Words len={len} kicker="Fees" title={['Fees that', 'add up.']} line="Every payment, balance and receipt in one place, for the bursar and for parents." />
      <Phone shot="fees" x={1250} y={560} scale={0.94} rot={-8} a={back} from={[200, 120]} seed={3} />
      <Phone shot="receipt" x={1560} y={600} scale={1.02} rot={4} a={front} from={[300, 160]} seed={4} />
      <Toast x={980} y={830} at={60} until={len - 24} icon="🧾" title="Receipt sent" sub="School fees · ₦60,000.00" tint={PASTELS[1]} />
    </AbsoluteFill>
  );
};

const Alerts: React.FC<{len: number}> = ({len}) => {
  const a = useIn(10) * useOut(len);
  return (
    <AbsoluteFill>
      <Words len={len} kicker="Alerts" title={['One tap reaches', 'every parent.']} line="School notices, meeting reminders, and a nudge only to parents who still owe fees." />
      <Phone shot="alerts" x={1400} y={560} scale={1.08} rot={3} a={a} from={[260, 60]} seed={5} />
      <Toast x={1580} y={250} at={40} until={len - 24} icon="📣" title="Parents only" sub="Resumption date · Just now" tint={PASTELS[3]} />
      <Toast x={1000} y={760} at={70} until={len - 24} icon="🔔" title="Reminder sent" sub="Only to parents who still owe" tint={PASTELS[2]} />
    </AbsoluteFill>
  );
};

const Quizzes: React.FC<{len: number}> = ({len}) => {
  const out = useOut(len);
  const back = useIn(8) * out;
  const front = useIn(20) * out;
  return (
    <AbsoluteFill>
      <Words len={len} kicker="Students" title={['Practice quizzes', 'and weekly stars.']} line="Teachers set quizzes, students practise at home, and the week's best get a shout-out." />
      <Phone shot="quiz" x={1250} y={560} scale={0.94} rot={-8} a={back} from={[200, 120]} seed={6} />
      <Phone shot="quiz-result" x={1560} y={600} scale={1.02} rot={4} a={front} from={[300, 160]} seed={7} />
      <Toast x={990} y={820} at={64} until={len - 24} icon="⭐" title="Weekly stars" sub="Top of BASIC 2 this week" tint={PASTELS[1]} />
    </AbsoluteFill>
  );
};

const FAN: [ShotId, number][] = [
  ['admin-home', -14],
  ['broadsheet', -7],
  ['parent-home', 0],
  ['fees', 7],
  ['alerts', 14],
];

const Closing: React.FC<{len: number}> = ({len}) => {
  const f = useCurrentFrame();
  const t = useIn(70);
  const u = useIn(86);
  const end = 1 - ramp(f, len - 30, len);
  return (
    <AbsoluteFill style={{opacity: end}}>
      {FAN.map(([shot, rot], i) => {
        const a = useIn(4 + i * 6, 15);
        const lift = ramp(f, 60, 90);
        return <Phone key={shot} shot={shot} x={960 + (i - 2) * 300} y={700 + Math.abs(i - 2) * 50 + lift * 120} scale={0.82} rot={rot} a={a} from={[0, 500]} seed={i} />;
      })}
      <div style={{position: 'absolute', left: 0, right: 0, top: 110, textAlign: 'center'}}>
        <div style={{fontFamily: POPPINS, fontWeight: 600, fontSize: 96, letterSpacing: -3, color: '#fff', opacity: t, transform: `translateY(${(1 - t) * 30}px)`}}>
          The whole school, <span style={{background: `linear-gradient(90deg, ${LIME}, ${GREEN})`, WebkitBackgroundClip: 'text', color: 'transparent'}}>one app.</span>
        </div>
        <div style={{display: 'inline-flex', gap: 18, marginTop: 30, opacity: u, transform: `translateY(${(1 - u) * 20}px)`}}>
          {['trideta.skynex.com.ng', 'Android app', 'by Skynex'].map((s, i) => (
            <div key={s} style={{fontFamily: ROBOTO, fontWeight: 600, fontSize: 30, color: i === 0 ? INK : '#fff', background: i === 0 ? '#fff' : 'rgba(255,255,255,.08)', border: '1px solid rgba(255,255,255,.14)', padding: '14px 28px', borderRadius: 999}}>
              {s}
            </div>
          ))}
        </div>
      </div>
    </AbsoluteFill>
  );
};

const SCENES: [React.FC<{len: number}>, number][] = [
  [Opening, 2],
  [Results, 3],
  [Parents, 3],
  [Fees, 3],
  [Alerts, 3],
  [Quizzes, 3],
];

/** Wipes a green bar across at each cut. */
const Cuts: React.FC = () => {
  const f = useCurrentFrame();
  let at = 0;
  const cuts: number[] = [];
  for (const [, bars] of SCENES) {
    at += bars * BAR;
    cuts.push(at);
  }
  return (
    <>
      {cuts.map((c) => {
        const p = interpolate(f, [c - 10, c + 8], [0, 1], {extrapolateLeft: 'clamp', extrapolateRight: 'clamp'});
        if (p <= 0 || p >= 1) return null;
        return <div key={c} style={{position: 'absolute', top: 0, bottom: 0, width: 10, left: `${p * 110 - 5}%`, background: GREEN, boxShadow: `0 0 80px 30px ${GREEN}66`, opacity: Math.sin(p * Math.PI)}} />;
      })}
    </>
  );
};

export const Film: React.FC = () => {
  let at = 0;
  return (
    <AbsoluteFill>
      <Backdrop />
      {SCENES.map(([S, bars], i) => {
        const from = at;
        const len = bars * BAR;
        at += len;
        return (
          <Sequence key={i} from={from} durationInFrames={len} layout="none">
            <S len={len} />
          </Sequence>
        );
      })}
      <Sequence from={at} durationInFrames={FILM_FRAMES - at} layout="none">
        <Closing len={FILM_FRAMES - at} />
      </Sequence>
      <Cuts />
      <Audio src={staticFile('web/film-music.wav')} />
    </AbsoluteFill>
  );
};
