// Parent: family profiles and PINs (lib/screens/family/family_gate_screen.dart, pin_widgets.dart).
import React from 'react';
import {useCurrentFrame} from 'remotion';
import durations from './durations.json';
import script from './script.json';
import {Tap, ramp} from '../../ui';
import {TD} from '../../theme';
import {ChildHome, ForgotSheet, PROFILES, ParentHome, PinSheet, Profile, ProfilesScreen, QuestionSheet, Ring, TILE_XY, pinKeyXY} from '../../parent-screens';
import {Intro as IntroCard, Outro as OutroCard, Phone, SceneDef, totalFrames} from '../../kit';

const pulse = (f: number, a: number, b: number) => ramp(f, a, a + 10) * (1 - ramp(f, b - 10, b));
const Layer: React.FC<{a: number; children: React.ReactNode}> = ({a, children}) =>
  a <= 0 ? null : <div style={{position: 'absolute', inset: 0, background: TD.bg, opacity: a}}>{children}</div>;

const NEW: Profile[] = PROFILES.map((p) => ({...p, note: 'Set a PIN'}));
const PARENT_SET: Profile[] = PROFILES.map((p) => ({...p, note: p.parent ? undefined : 'Set a PIN'}));
const ALL_SET: Profile[] = PROFILES;

/** Taps four PIN keys starting at `from`, 12 frames apart. Returns how many are filled and which key is down. */
const typing = (f: number, from: number, keys: string[]) => {
  const filled = keys.filter((_, i) => f >= from + i * 12).length;
  const down = keys.find((_, i) => f >= from + i * 12 && f < from + i * 12 + 5);
  return {filled, down};
};
const KeyTaps: React.FC<{from: number; keys: string[]}> = ({from, keys}) => (
  <>
    {keys.map((k, i) => {
      const [x, y] = pinKeyXY(k);
      return <Tap key={i} x={x} y={y} at={from + i * 12} show={[from + i * 12 - 6, from + i * 12 + 8]} />;
    })}
  </>
);

const Intro: React.FC<{len: number}> = ({len}) => (
  <IntroCard len={len} kicker="TRIDETA · FOR PARENTS" title="Family profiles and PINs">
    <ProfilesScreen profiles={ALL_SET} />
  </IntroCard>
);

const Who: React.FC<{len: number}> = () => {
  const f = useCurrentFrame();
  const [x, y] = TILE_XY(0);
  return (
    <Phone>
      <div style={{opacity: ramp(f, 0, 10)}}>
        <ProfilesScreen profiles={NEW} glows={[pulse(f, 30, 140), pulse(f, 40, 140), pulse(f, 50, 140)]} />
      </div>
      <Tap x={x} y={y} at={190} />
    </Phone>
  );
};

const PIN = ['2', '5', '8', '0'];
const Create: React.FC<{len: number}> = () => {
  const f = useCurrentFrame();
  const again = f >= 100;
  const t = typing(f, again ? 120 : 30, PIN);
  return (
    <Phone>
      <ProfilesScreen profiles={NEW} />
      <PinSheet
        appear={ramp(f, 0, 14)}
        title={again ? 'Type the PIN again' : 'Create your PIN'}
        subtitle={again ? undefined : 'Choose 4 numbers that are easy for you to remember.'}
        filled={again ? (f >= 120 ? t.filled : 0) : t.filled}
        pressed={t.down}
      />
      <KeyTaps from={30} keys={PIN} />
      <KeyTaps from={120} keys={PIN} />
    </Phone>
  );
};

const Q = 'What was my first school called?';
const A = 'Unity Primary';
const Question: React.FC<{len: number}> = () => {
  const f = useCurrentFrame();
  const q = Q.slice(0, Math.max(0, Math.floor((f - 24) / 2.2)));
  const a = A.slice(0, Math.max(0, Math.floor((f - 140) / 3)));
  const saveAt = 236;
  const done = ramp(f, saveAt + 10, saveAt + 24);
  return (
    <Phone>
      <ProfilesScreen profiles={NEW} />
      {done < 1 && (
        <div style={{opacity: 1 - done}}>
          <QuestionSheet q={q} a={a} focus={f < 130 ? 'q' : 'a'} caret={Math.floor(f / 15) % 2 === 0} pressed={f >= saveAt && f < saveAt + 6 ? 1 : 0} />
        </div>
      )}
      <Layer a={done}>
        <ParentHome />
      </Layer>
      <Tap x={195} y={575} at={18} />
      <Tap x={195} y={637} at={134} />
      <Tap x={195} y={713} at={saveAt} />
    </Phone>
  );
};

const KID_PIN = ['1', '4', '7', '9'];
const Child: React.FC<{len: number}> = () => {
  const f = useCurrentFrame();
  const [x, y] = TILE_XY(1);
  const tapAt = 50;
  const sheet = ramp(f, tapAt + 6, tapAt + 18) * (1 - ramp(f, 186, 196));
  const again = f >= 128;
  const t = typing(f, again ? 140 : 76, KID_PIN);
  const home = ramp(f, 192, 206);
  return (
    <Phone>
      <ProfilesScreen profiles={PARENT_SET} glows={[0, pulse(f, 10, tapAt + 4)]} />
      {sheet > 0 && (
        <PinSheet appear={sheet} title={again ? 'Type the PIN again' : "Create Aisha's PIN"} subtitle={again ? undefined : 'Choose 4 numbers that are easy for you to remember.'} filled={t.filled} pressed={t.down} />
      )}
      <Layer a={home}>
        <ChildHome quizGlow={pulse(f, 230, 330)} />
      </Layer>
      <Tap x={x} y={y} at={tapAt} />
      <KeyTaps from={76} keys={KID_PIN} />
      <KeyTaps from={140} keys={KID_PIN} />
    </Phone>
  );
};

const Switch: React.FC<{len: number}> = () => {
  const f = useCurrentFrame();
  const tapAt = 120;
  return (
    <Phone>
      <ParentHome />
      <Ring on={pulse(f, 40, tapAt + 4)} x={274} y={16} w={44} h={44} r={22} />
      <Layer a={ramp(f, tapAt + 8, tapAt + 20)}>
        <ProfilesScreen profiles={ALL_SET} />
      </Layer>
      <Tap x={296} y={38} at={tapAt} />
    </Phone>
  );
};

const Forgot: React.FC<{len: number}> = () => {
  const f = useCurrentFrame();
  const [x, y] = TILE_XY(1);
  const forgotAt = 110;
  const pin = ramp(f, 26, 38) * (1 - ramp(f, forgotAt + 4, forgotAt + 14));
  const sheet = ramp(f, forgotAt + 14, forgotAt + 28);
  const ans = 'Blue'.slice(0, Math.max(0, Math.floor((f - 170) / 5)));
  return (
    <Phone>
      <ProfilesScreen profiles={ALL_SET} />
      {pin > 0 && <PinSheet appear={pin} title="Enter Aisha's PIN" filled={0} below="Forgot PIN?" belowGlow={pulse(f, 50, forgotAt + 4)} />}
      {sheet > 0 && <ForgotSheet appear={sheet} answer={ans} focus={f >= 160} caret={Math.floor(f / 15) % 2 === 0} linkGlow={pulse(f, 260, 380)} />}
      <Tap x={x} y={y} at={18} />
      <Tap x={195} y={PIN_BELOW_Y} at={forgotAt} />
    </Phone>
  );
};
const PIN_BELOW_Y = 214 + 186 + 3 * 84 + 42 + 22;

const Outro: React.FC<{len: number}> = ({len}) => (
  <OutroCard len={len} steps={['Pick a profile', 'Type its PIN', 'Switch whenever you need']}>
    <ProfilesScreen profiles={ALL_SET} />
  </OutroCard>
);

export const SCENES: SceneDef[] = [
  {id: 'intro', Screen: Intro},
  {id: 'who', caption: ['Step 1', 'Pick your profile'], Screen: Who},
  {id: 'create', caption: ['Step 2', 'Create a PIN'], Screen: Create},
  {id: 'question', caption: ['Step 3', 'Add a security question'], Screen: Question},
  {id: 'child', caption: ['Step 4', "Set each child's PIN"], Screen: Child},
  {id: 'switch', caption: ['Tip', 'Switch profile'], Screen: Switch},
  {id: 'forgot', caption: ['Tip', 'Forgot a PIN?'], Screen: Forgot},
  {id: 'outro', extra: 40, Screen: Outro},
];

export const parentProfiles = {id: 'parent-profiles', scenes: SCENES, durations, script, frames: totalFrames(SCENES, durations, script)};
