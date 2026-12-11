// Shared pieces for every Trideta tutorial video (1080 x 1920, 30 fps):
// background, step caption, subtitles, phone frame, callouts, intro/outro,
// and the timeline that lines each scene up with its voice clip.
import React from 'react';
import {Audio, Sequence, staticFile, useCurrentFrame} from 'remotion';

// Every layer is an explicit 1080 x 1920 box (not AbsoluteFill), so the scenes
// keep their layout when the 720p version scales the whole canvas down.
const CANVAS: React.CSSProperties = {position: 'absolute', left: 0, top: 0, width: 1080, height: 1920};
import {TD} from './theme';
import {POPPINS, ROBOTO, T, ramp, useSpring} from './ui';
import {PHONE_H, PHONE_W, STATUS_H, StatusBar} from './screens';

export const FPS = 30;
export const LEAD = 8; // frames of picture before the voice starts
export const TAIL = 22; // frames after the voice ends

export type Durations = Record<string, {seconds: number; frames: number}>;
export type ScriptLine = {id: string; text: string};
export type SceneDef = {
  id: string;
  caption?: [string, string] | null;
  /** Solid band behind the caption (when the phone is zoomed in under it). */
  solid?: boolean;
  /** Extra frames after the voice (e.g. a longer ending). */
  extra?: number;
  Screen: React.FC<{len: number}>;
};

export const timeline = (scenes: SceneDef[], durations: Durations, script: ScriptLine[]) => {
  let at = 0;
  return scenes.map((s) => {
    const d = durations[s.id];
    if (!d) throw new Error(`No voice clip for scene "${s.id}"`);
    const len = LEAD + d.frames + TAIL + (s.extra ?? 0);
    const text = script.find((x) => x.id === s.id)?.text ?? '';
    const out = {...s, from: at, len, text, voiceFrames: d.frames};
    at += len;
    return out;
  });
};
export const totalFrames = (scenes: SceneDef[], durations: Durations, script: ScriptLine[]) => {
  const t = timeline(scenes, durations, script);
  return t[t.length - 1].from + t[t.length - 1].len;
};

/** One whole tutorial: background + every scene with its caption, subtitles and voice. */
export const Tutorial: React.FC<{voiceDir: string; scenes: SceneDef[]; durations: Durations; script: ScriptLine[]}> = ({
  voiceDir,
  scenes,
  durations,
  script,
}) => (
  <div style={CANVAS}>
    <Background />
    {timeline(scenes, durations, script).map((s) => (
      <Sequence key={s.id} from={s.from} durationInFrames={s.len} name={s.id} layout="none">
        <div style={CANVAS}>
        <s.Screen len={s.len} />
        {s.caption && <Caption step={s.caption[0]} title={s.caption[1]} solid={s.solid} />}
        <Subtitles text={s.text} voiceFrames={s.voiceFrames} />
        <Sequence from={LEAD} layout="none">
          <Audio src={staticFile(`voice/${voiceDir}/${s.id}.wav`)} />
        </Sequence>
        </div>
      </Sequence>
    ))}
  </div>
);

// ---------------- layout ----------------

export const SCALE = 1.7;
export const BEZEL = 11;
export const PHONE_TOP = 330;
/** Canvas y of a point that is `y` logical px below the top of the app area. */
export const canvasY = (y: number) => PHONE_TOP + (BEZEL + STATUS_H + y) * SCALE;

export const Background: React.FC = () => {
  const f = useCurrentFrame();
  const blob = (x: number, y: number, r: number, c: string, sp: number) => (
    <div
      style={{
        position: 'absolute',
        left: x + Math.sin(f / sp) * 40,
        top: y + Math.cos(f / sp) * 40,
        width: r,
        height: r,
        borderRadius: '50%',
        background: c,
        filter: 'blur(60px)',
      }}
    />
  );
  return (
    <div style={{...CANVAS, background: '#F4F4F6', overflow: 'hidden'}}>
      {blob(-200, 120, 700, '#D9FBF3', 90)}
      {blob(560, 600, 760, '#E3E8FF', 110)}
      {blob(-120, 1250, 720, '#F6E3FF', 100)}
      {blob(620, 1500, 560, '#FFF1CC', 120)}
    </div>
  );
};

export const Caption: React.FC<{step: string; title: string; solid?: boolean}> = ({step, title, solid}) => {
  const a = useSpring(2);
  return (
    <>
      {solid && (
        <div
          style={{
            position: 'absolute',
            left: 0,
            right: 0,
            top: 0,
            height: 360,
            background: 'linear-gradient(#F4F4F6 0%, #F4F4F6 78%, rgba(244,244,246,0) 100%)',
          }}
        />
      )}
      <div style={{position: 'absolute', top: 96, left: 0, right: 0, textAlign: 'center', opacity: a, transform: `translateY(${(1 - a) * 24}px)`}}>
        <div
          style={{
            display: 'inline-block',
            padding: '10px 26px',
            borderRadius: 999,
            background: TD.ink,
            color: '#fff',
            fontFamily: ROBOTO,
            fontWeight: 700,
            fontSize: 30,
            letterSpacing: 3,
            textTransform: 'uppercase',
          }}
        >
          {step}
        </div>
        <div style={{fontFamily: POPPINS, fontWeight: 600, fontSize: 64, letterSpacing: -1.5, color: TD.ink, marginTop: 22}}>{title}</div>
      </div>
    </>
  );
};

export const Subtitles: React.FC<{text: string; voiceFrames: number}> = ({text, voiceFrames}) => {
  const f = useCurrentFrame() - LEAD;
  const parts = text.match(/[^.?!:]+[.?!:]+/g)?.map((s) => s.trim()) ?? [text];
  const total = parts.reduce((a, s) => a + s.length, 0);
  let acc = 0;
  let current = parts[parts.length - 1];
  for (const p of parts) {
    const end = ((acc + p.length) / total) * voiceFrames;
    if (f < end) {
      current = p;
      break;
    }
    acc += p.length;
  }
  if (f < -LEAD + 4) return null;
  return (
    <div style={{position: 'absolute', left: 50, right: 50, bottom: 40, display: 'flex', justifyContent: 'center'}}>
      <div
        style={{
          background: 'rgba(11,11,12,0.88)',
          color: '#fff',
          fontFamily: ROBOTO,
          fontWeight: 500,
          fontSize: 38,
          lineHeight: 1.3,
          padding: '16px 30px',
          borderRadius: 28,
          textAlign: 'center',
          maxWidth: 980,
        }}
      >
        {current}
      </div>
    </div>
  );
};

export const Phone: React.FC<{children: React.ReactNode; y?: number; opacity?: number; offline?: boolean}> = ({
  children,
  y = 0,
  opacity = 1,
  offline,
}) => {
  const w = (PHONE_W + BEZEL * 2) * SCALE;
  return (
    <div
      style={{
        position: 'absolute',
        left: (1080 - w) / 2,
        top: PHONE_TOP + y,
        width: PHONE_W + BEZEL * 2,
        height: PHONE_H + BEZEL * 2,
        transform: `scale(${SCALE})`,
        transformOrigin: 'top left',
        opacity,
      }}
    >
      <div style={{width: '100%', height: '100%', background: '#111214', borderRadius: 58, padding: BEZEL, boxShadow: '0 30px 80px rgba(20,20,40,0.22)'}}>
        <div style={{width: PHONE_W, height: PHONE_H, background: TD.bg, borderRadius: 47, overflow: 'hidden', position: 'relative', fontFamily: ROBOTO}}>
          <StatusBar offline={offline} />
          <div style={{position: 'absolute', top: STATUS_H, left: 0, right: 0, bottom: 0}}>{children}</div>
        </div>
      </div>
    </div>
  );
};

/** Zooms the whole phone around a canvas point, so nothing gets cropped sideways. */
export const Zoom: React.FC<{z: number; originY: number; children: React.ReactNode}> = ({z, originY, children}) => (
  <div style={{position: 'absolute', inset: 0, transform: `scale(${z})`, transformOrigin: `540px ${originY}px`}}>{children}</div>
);

/** A dark speech-bubble callout (explanation, not part of the app). */
export const Callout: React.FC<{x: number; y: number; text: string; a: number; icon?: React.ReactNode}> = ({x, y, text, a, icon}) => (
  <div
    style={{
      position: 'absolute',
      left: x,
      top: y,
      opacity: a,
      transform: `translateY(${(1 - a) * 12}px) scale(${0.96 + a * 0.04})`,
      background: TD.ink,
      color: '#fff',
      fontFamily: ROBOTO,
      fontWeight: 500,
      fontSize: 34,
      padding: '18px 26px',
      borderRadius: 26,
      boxShadow: '0 14px 40px rgba(0,0,0,0.25)',
      display: 'flex',
      alignItems: 'center',
      gap: 14,
      maxWidth: 760,
      lineHeight: 1.3,
    }}
  >
    {icon}
    {text}
  </div>
);

export const fade = (f: number, len: number) => Math.min(ramp(f, 0, 8), 1 - ramp(f, len - 4, len));

/** Title card with the phone rising in underneath. */
export const Intro: React.FC<{len: number; kicker: string; title: string; children: React.ReactNode}> = ({len, kicker, title, children}) => {
  const f = useCurrentFrame();
  const t = useSpring(4);
  const s = useSpring(14);
  const ph = useSpring(26, {damping: 18, stiffness: 70} as never);
  return (
    <>
      <div style={{position: 'absolute', top: 120, left: 0, right: 0, textAlign: 'center'}}>
        <div style={{opacity: s, fontFamily: ROBOTO, fontWeight: 700, fontSize: 30, letterSpacing: 4, color: TD.muted}}>{kicker}</div>
        <div
          style={{
            opacity: t,
            transform: `translateY(${(1 - t) * 30}px)`,
            fontFamily: POPPINS,
            fontWeight: 600,
            fontSize: title.length > 20 ? 72 : 92,
            letterSpacing: -2.5,
            color: TD.ink,
            marginTop: 16,
            padding: '0 40px',
          }}
        >
          {title}
        </div>
      </div>
      <Phone y={(1 - ph) * 900} opacity={Math.min(1, ph * 1.5) * (1 - ramp(f, len - 6, len))}>
        {children}
      </Phone>
    </>
  );
};

/** "That's it!" recap with numbered steps and the Trideta name. */
export const Outro: React.FC<{len: number; steps: string[]; children?: React.ReactNode}> = ({steps, children}) => {
  const f = useCurrentFrame();
  const out = ramp(f, 0, 18);
  return (
    <>
      {children && (
        <Phone y={out * 120} opacity={1 - out}>
          {children}
        </Phone>
      )}
      <div style={{position: 'absolute', top: 380, left: 110, right: 110}}>
        <div style={{opacity: ramp(f, 12, 24), fontFamily: POPPINS, fontWeight: 600, fontSize: 88, letterSpacing: -2, color: TD.ink, textAlign: 'center'}}>
          {"That's it!"}
        </div>
        <div style={{marginTop: 70, display: 'flex', flexDirection: 'column', gap: 34}}>
          {steps.map((s, i) => {
            const a = ramp(f, 40 + i * 26, 54 + i * 26);
            return (
              <div
                key={i}
                style={{
                  opacity: a,
                  transform: `translateX(${(1 - a) * -40}px)`,
                  display: 'flex',
                  alignItems: 'center',
                  gap: 30,
                  background: '#FFFFFF',
                  borderRadius: 40,
                  padding: '30px 36px',
                  boxShadow: '0 10px 30px rgba(20,20,40,0.08)',
                }}
              >
                <div
                  style={{
                    width: 84,
                    height: 84,
                    flexShrink: 0,
                    borderRadius: 26,
                    background: [TD.blue, TD.yellow, TD.mint, TD.purple][i % 4],
                    display: 'flex',
                    alignItems: 'center',
                    justifyContent: 'center',
                    fontFamily: POPPINS,
                    fontWeight: 600,
                    fontSize: 40,
                    color: TD.ink,
                  }}
                >
                  {i + 1}
                </div>
                <div style={{fontFamily: POPPINS, fontWeight: 600, fontSize: 46, letterSpacing: -1, color: TD.ink, lineHeight: 1.15}}>{s}</div>
              </div>
            );
          })}
        </div>
        <div style={{opacity: ramp(f, 150, 166), marginTop: 110, textAlign: 'center'}}>
          <div style={{fontFamily: POPPINS, fontWeight: 700, fontSize: 64, letterSpacing: -1.5, color: TD.ink}}>Trideta</div>
          <T size={32} weight={400} color={TD.muted} style={{marginTop: 6}}>
            School management made simple
          </T>
        </div>
      </div>
    </>
  );
};
