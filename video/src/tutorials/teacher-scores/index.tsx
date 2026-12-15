// Teacher: how to enter scores (lib/screens/admin/result_computation_screen.dart).
import React from 'react';
import {useCurrentFrame} from 'remotion';
import durations from './durations.json';
import script from './script.json';
import {TD} from '../../theme';
import {Dialog, Icon, POPPINS, ROBOTO, Tap, ramp} from '../../ui';
import {HomeScreen, LockSheet, PHONE_H, PUPILS, Pupil, STATUS_H, ScoresScreen, DropMenu} from '../../screens';
import {Callout, Intro as IntroCard, Outro as OutroCard, Phone, SceneDef, Zoom, fade, totalFrames} from '../../kit';

// ---------------- typing helper ----------------

type Key = {at: number; card: number; box: number; value: string};
const applyKeys = (base: Pupil[], keys: Key[], f: number) => {
  const out = base.map((p) => ({...p, v: [...p.v] as Pupil['v']}));
  for (const k of keys) if (f >= k.at) out[k.card].v[k.box] = k.value;
  return out;
};

const FILLED: Pupil['v'][] = [
  ['5', '9', '21', '52'],
  ['4', '8', '18', '41'],
  ['3', '6', '15', '28'],
  ['5', '7', '20', '45'],
  ['4', '9', '22', '38'],
];
const filled = (n = 5) => PUPILS.map((p, i) => ({...p, v: i < n ? FILLED[i] : p.v}));

// ---------------- scenes ----------------

const Intro: React.FC<{len: number}> = ({len}) => (
  <IntroCard len={len} kicker="TRIDETA · FOR TEACHERS" title="How to enter scores">
    <HomeScreen />
  </IntroCard>
);

const Home: React.FC<{len: number}> = ({len}) => {
  const f = useCurrentFrame();
  const tapAt = 175;
  const hl = ramp(f, 110, 130) * (1 - ramp(f, tapAt + 6, tapAt + 16));
  return (
    <Phone>
      <div style={{opacity: fade(f, len + 8)}}>
        <HomeScreen highlight={hl} />
      </div>
      <Tap x={200} y={410} at={tapAt} show={[140, tapAt + 16]} />
    </Phone>
  );
};

const Lock: React.FC<{len: number}> = ({len}) => {
  const f = useCurrentFrame();
  const appear = ramp(f, 0, 12) * (1 - ramp(f, len - 10, len));
  const done = ramp(f, 120, 124);
  const pulse = f < 120 ? (Math.sin(f / 5) + 1) / 2 : 0;
  return (
    <Phone>
      <HomeScreen />
      <LockSheet appear={appear} done={done} pulse={pulse} />
      <Tap x={195} y={624} at={112} show={[88, 132]} />
    </Phone>
  );
};

const CLASSES = ['BASIC 1', 'BASIC 2', 'BASIC 3', 'BASIC 4'];
const SUBJECTS = ['ENGLISH LANGUAGE', 'MATHEMATICS', 'BASIC SCIENCE', 'SOCIAL STUDIES'];

const Pick: React.FC<{len: number}> = () => {
  const f = useCurrentFrame();
  // Field centres (logical, inside the screen area below the status bar).
  const classY = 44 + 14 + 8 + 26 + 12 + 29; // header + margins + tags + gap + half field
  const subjectY = classY + 58 + 12;
  const classOpen = f >= 70 && f < 112;
  const subjectOpen = f >= 150 && f < 196;
  const classValue = f >= 112 ? 'BASIC 2' : undefined;
  const subjectValue = f >= 196 ? 'MATHEMATICS' : undefined;
  return (
    <Phone>
      <div style={{opacity: ramp(f, 0, 8)}}>
        <ScoresScreen classValue={classValue} subjectValue={subjectValue} focusField={classOpen ? 'class' : subjectOpen ? 'subject' : undefined}>
          {classOpen && <DropMenu top={classY + 29 - 44 - 8 + 6} items={CLASSES} selected={f >= 96 ? 1 : -1} appear={ramp(f, 70, 78)} />}
          {subjectOpen && <DropMenu top={subjectY + 29 - 44 - 8 + 6} items={SUBJECTS} selected={f >= 180 ? 1 : -1} appear={ramp(f, 150, 158)} />}
        </ScoresScreen>
      </div>
      <Tap x={195} y={classY} at={66} />
      <Tap x={120} y={classY + 29 + 6 + 8 + 50 + 21} at={104} />
      <Tap x={195} y={subjectY} at={146} />
      <Tap x={150} y={subjectY + 29 + 6 + 8 + 50 + 21} at={188} />
    </Phone>
  );
};

const List: React.FC<{len: number}> = () => {
  const f = useCurrentFrame();
  return (
    <Phone>
      <ScoresScreen classValue="BASIC 2" subjectValue="MATHEMATICS" pupils={PUPILS} cardsIn={(i) => ramp(f, 10 + i * 8, 26 + i * 8)} />
    </Phone>
  );
};

const ZOOM = 1.55;

const TYPE_KEYS: Key[] = [
  {at: 46, card: 0, box: 0, value: '5'},
  {at: 84, card: 0, box: 1, value: '9'},
  {at: 120, card: 0, box: 2, value: '2'},
  {at: 128, card: 0, box: 2, value: '21'},
  {at: 166, card: 0, box: 3, value: '6'},
  {at: 174, card: 0, box: 3, value: '60'}, // typed 67: the app stops at 60
  {at: 262, card: 0, box: 3, value: '6'},
  {at: 268, card: 0, box: 3, value: ''},
  {at: 280, card: 0, box: 3, value: '5'},
  {at: 288, card: 0, box: 3, value: '52'},
];

const TypeScene: React.FC<{len: number}> = () => {
  const f = useCurrentFrame();
  const z = 1 + (ZOOM - 1) * ramp(f, 0, 26);
  const pupils = applyKeys(PUPILS, TYPE_KEYS, f);
  const box = f < 70 ? 0 : f < 108 ? 1 : f < 150 ? 2 : 3;
  const warn = ramp(f, 178, 190) * (1 - ramp(f, 252, 262));
  return (
    <>
      <Zoom z={z} originY={1010}>
        <Phone>
          <ScoresScreen
            classValue="BASIC 2"
            subjectValue="MATHEMATICS"
            pupils={pupils}
            focus={f >= 30 ? {card: 0, box, caret: Math.floor(f / 15) % 2 === 0} : undefined}
          />
        </Phone>
      </Zoom>
      <Callout x={150} y={1440} a={warn} text="Typed 67? The app stops at 60, the highest Exam score." />
    </>
  );
};

const TotalScene: React.FC<{len: number}> = ({len}) => {
  const f = useCurrentFrame();
  const z = 1 + (ZOOM - 1) * (1 - ramp(f, len - 40, len - 10));
  const done = applyKeys(PUPILS, TYPE_KEYS, 9999);
  const more: Key[] = [];
  FILLED.slice(1, 3).forEach((v, n) => v.forEach((val, b) => more.push({at: 90 + n * 30 + b * 6, card: n + 1, box: b, value: val})));
  const pupils = applyKeys(done, more, f);
  const pulse = Math.max(0, Math.sin((f / 30) * Math.PI)) * (1 - ramp(f, 30, 40));
  const legend = ramp(f, 40, 56) * (1 - ramp(f, len - 40, len - 30));
  const grades: [string, string, string][] = [
    ['A', '75+', TD.success],
    ['B', '65+', TD.info],
    ['C', '50+', TD.warning],
    ['D', '40+', TD.warning],
    ['E', '35+', TD.danger],
    ['F', '0+', TD.danger],
  ];
  return (
    <>
      <Zoom z={z} originY={1010}>
        <Phone>
          <ScoresScreen classValue="BASIC 2" subjectValue="MATHEMATICS" pupils={pupils} badgePulse={pulse} />
        </Phone>
      </Zoom>
      <div
        style={{
          position: 'absolute',
          left: 90,
          right: 90,
          top: 1560,
          opacity: legend,
          transform: `translateY(${(1 - legend) * 20}px)`,
          background: TD.ink,
          borderRadius: 30,
          padding: '22px 28px',
          display: 'flex',
          justifyContent: 'space-between',
          boxShadow: '0 14px 40px rgba(0,0,0,0.25)',
        }}
      >
        {grades.map(([g, r, c]) => (
          <div key={g} style={{textAlign: 'center'}}>
            <div style={{fontFamily: POPPINS, fontWeight: 700, fontSize: 44, color: c === TD.ink ? '#fff' : lighten(c)}}>{g}</div>
            <div style={{fontFamily: ROBOTO, fontSize: 26, color: '#C9CBD1'}}>{r}</div>
          </div>
        ))}
      </div>
    </>
  );
};

// Brighter versions of the tone colours for the dark legend card (app dark-mode tones).
const lighten = (c: string) =>
  ({[TD.success]: '#4ADE80', [TD.info]: '#8EA2FF', [TD.warning]: '#F6C453', [TD.danger]: '#FF6B70'})[c] ?? c;

const SAVE_Y = PHONE_H - STATUS_H - 14 - 28;

const SaveScene: React.FC<{len: number}> = () => {
  const f = useCurrentFrame();
  const tapAt = 60;
  const loading = f >= tapAt && f < 112 ? f : undefined;
  const dlg = ramp(f, 112, 124) * (1 - ramp(f, 214, 222));
  return (
    <Phone>
      <ScoresScreen classValue="BASIC 2" subjectValue="MATHEMATICS" pupils={filled()} saveLoading={loading} savePressed={f >= tapAt && f < tapAt + 6 ? 1 : 0} />
      {dlg > 0 && (
        <Dialog
          appear={dlg}
          icon="check"
          iconColor={TD.success}
          iconBg={TD.mint}
          title="Success"
          message="All scores for BASIC 2 - MATHEMATICS have been saved securely."
          ok="Done"
        />
      )}
      <Tap x={195} y={SAVE_Y} at={tapAt} />
      <Tap x={195} y={470} at={206} />
    </Phone>
  );
};

const OfflineScene: React.FC<{len: number}> = () => {
  const f = useCurrentFrame();
  const tapAt = 64;
  const loading = f >= tapAt && f < 96 ? f : undefined;
  const dlg = ramp(f, 96, 108) * (1 - ramp(f, 214, 222));
  const off = f < 236;
  const c1 = ramp(f, 10, 22) * (1 - ramp(f, 56, 64));
  const c2 = ramp(f, 240, 254);
  return (
    <>
      <Phone offline={off}>
        <ScoresScreen classValue="BASIC 2" subjectValue="MATHEMATICS" pupils={filled()} saveLoading={loading} savePressed={f >= tapAt && f < tapAt + 6 ? 1 : 0} />
        {dlg > 0 && (
          <Dialog
            appear={dlg}
            icon="check"
            iconColor={TD.success}
            iconBg={TD.mint}
            title="Saved on this phone"
            message="There is no usable internet right now. The scores for BASIC 2 - MATHEMATICS are saved on this phone and will upload automatically."
            ok="Done"
          />
        )}
        <Tap x={195} y={SAVE_Y} at={tapAt} />
        <Tap x={195} y={492} at={206} />
      </Phone>
      <Callout x={250} y={1210} a={c1} text="No internet right now" icon={<Icon name="wifi_off" size={40} color="#FF6B70" />} />
      <Callout x={170} y={1210} a={c2} text="Back online: scores upload by themselves" icon={<Icon name="cloud_done" size={40} color="#4ADE80" />} />
    </>
  );
};

const LockedScene: React.FC<{len: number}> = () => {
  const f = useCurrentFrame();
  const c = ramp(f, 150, 164);
  return (
    <>
      <Phone>
        <div style={{opacity: ramp(f, 0, 8)}}>
          <ScoresScreen classValue="BASIC 2" subjectValue="MATHEMATICS" pupils={filled()} locked />
        </div>
        <Tap x={195} y={SAVE_Y} at={110} />
      </Phone>
      <Callout x={170} y={1480} a={c} text="Need a change? Tell your school admin." icon={<Icon name="lock" size={38} color="#F6C453" />} />
    </>
  );
};

const Outro: React.FC<{len: number}> = ({len}) => (
  <OutroCard len={len} steps={['Pick the class and subject', 'Type the scores', 'Tap Save scores']}>
    <ScoresScreen classValue="BASIC 2" subjectValue="MATHEMATICS" pupils={filled()} />
  </OutroCard>
);

export const SCENES: SceneDef[] = [
  {id: 'intro', Screen: Intro},
  {id: 'home', caption: ['Step 1', 'Open Enter scores'], Screen: Home},
  {id: 'lock', caption: ['Step 2', "Confirm it's you"], Screen: Lock},
  {id: 'pick', caption: ['Step 3', 'Choose class and subject'], Screen: Pick},
  {id: 'list', caption: ['Step 4', 'Your pupils appear'], Screen: List},
  {id: 'type', caption: ['Step 5', 'Type the scores'], solid: true, Screen: TypeScene},
  {id: 'total', caption: ['Step 5', 'Check the total and grade'], solid: true, Screen: TotalScene},
  {id: 'save', caption: ['Step 6', 'Tap Save scores'], Screen: SaveScene},
  {id: 'offline', caption: ['Tip', 'No internet? No problem'], Screen: OfflineScene},
  {id: 'locked', caption: ['Good to know', 'Published results are locked'], Screen: LockedScene},
  {id: 'outro', extra: 40, Screen: Outro},
];

export const teacherScores = {
  id: 'teacher-scores',
  scenes: SCENES,
  durations,
  script,
  frames: totalFrames(SCENES, durations, script),
};
