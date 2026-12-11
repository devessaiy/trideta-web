// Teacher: daily attendance (lib/screens/teacher/teacher_student_roster_screen.dart).
import React from 'react';
import {useCurrentFrame} from 'remotion';
import durations from './durations.json';
import script from './script.json';
import {TD} from '../../theme';
import {Avatar, Button, Chip, Field, H, Header, Icon, Pill, Segmented, Snack, T, Tag, Tap, U, ramp} from '../../ui';
import {DropMenu, HOME_Y, HomeScreen, LockSheet, PHONE_H, PUPILS, STATUS_H} from '../../screens';
import {Intro as IntroCard, Outro as OutroCard, Phone, SceneDef, fade, totalFrames} from '../../kit';

const STATUSES = ['Punctual', 'Late', 'Absent', 'Sick'] as const;
type Status = (typeof STATUSES)[number] | null;
const STATUS_BG: Record<string, string> = {Punctual: TD.mint, Late: TD.yellow, Absent: TD.red, Sick: TD.purple};
const LOCK_MSG = 'Authenticate to view student roster and attendance.';

// Layout (logical px below the status bar), matching the Flutter paddings.
const FIELD_Y = 58 + 29; // class dropdown centre
const SEG_Y = 128 + 27; // Class list / Scan QR
const LIST_TOP = 226;
const CARD_H = 123;
const statusX = (k: number) => 20 + 14 + 38 + k * 82;
const statusY = (card: number) => LIST_TOP + card * CARD_H + 14 + 42 + 10 + 17;
const SAVE_Y = PHONE_H - STATUS_H - 12 - 28;

// Surname first, as in the app's class list.
const NAMES = PUPILS.map((p) => {
  const [first, last] = p.name.split(' ');
  return {name: `${last} ${first}`, adm: p.adm};
});

const PupilRow: React.FC<{i: number; status: Status}> = ({i, status}) => (
  <div style={{background: TD.card, borderRadius: 24, padding: 14, marginBottom: 8}}>
    <div style={{display: 'flex', alignItems: 'center', gap: 12}}>
      <Avatar name={NAMES[i].name} i={i} />
      <div style={{flex: 1}}>
        <T size={15}>{NAMES[i].name}</T>
        <U size={12}>{NAMES[i].adm}</U>
      </div>
      {!status && <Tag text="Not marked" />}
      <div style={{width: 36, height: 36, borderRadius: 18, background: TD.bg, display: 'flex', alignItems: 'center', justifyContent: 'center'}}>
        <Icon name="qr_code" size={18} />
      </div>
    </div>
    <div style={{display: 'flex', gap: 6, marginTop: 10}}>
      {STATUSES.map((s) => (
        <div key={s} style={{flex: 1, padding: '9px 0', borderRadius: 14, background: status === s ? STATUS_BG[s] : TD.bg, textAlign: 'center'}}>
          <T size={12.5} weight={status === s ? 800 : 600} color={status === s ? TD.ink : TD.muted}>
            {s}
          </T>
        </div>
      ))}
    </div>
  </div>
);

const RosterScreen: React.FC<{
  classValue?: string;
  focusField?: boolean;
  tab?: number;
  statuses?: Status[];
  total?: number;
  pressed?: number;
  countGlow?: number;
  children?: React.ReactNode;
}> = ({classValue, focusField, tab = 0, statuses, total = 25, pressed, countGlow = 0, children}) => {
  const marked = statuses ? statuses.filter(Boolean).length : 0;
  const count = total === 25 && statuses && marked === statuses.length && marked === 5 ? 25 : marked;
  return (
    <div style={{position: 'absolute', inset: 0, display: 'flex', flexDirection: 'column'}}>
      <Header title="Class roster" />
      <div style={{padding: '0 20px', display: 'flex', flexDirection: 'column', gap: 12}}>
        <Field label="Class" value={classValue} icon="class" focused={focusField} />
        <Segmented labels={['Class list', 'Scan QR']} index={tab} />
      </div>
      {tab === 0 && statuses && (
        <>
          <div style={{display: 'flex', alignItems: 'center', padding: '10px 20px 8px'}}>
            <T size={14} style={{flex: 1}}>
              Monday 7 December
            </T>
            <div style={{borderRadius: 12, boxShadow: countGlow > 0 ? `0 0 0 ${2 + countGlow * 3}px rgba(79,91,213,${0.5 * countGlow})` : 'none'}}>
              <Tag text={`${count} of ${total} marked`} tone={count === total ? 'success' : 'info'} />
            </div>
          </div>
          <div style={{flex: 1, overflow: 'hidden', padding: '0 20px'}}>
            {statuses.map((s, i) => (
              <PupilRow key={i} i={i} status={s} />
            ))}
          </div>
          <div style={{padding: '4px 20px 12px', background: TD.bg}}>
            <Button label="Save attendance" icon="check" pressed={pressed} />
          </div>
        </>
      )}
      {tab === 0 && !statuses && (
        <div style={{display: 'flex', flexDirection: 'column', alignItems: 'center', textAlign: 'center', padding: '80px 24px 0'}}>
          <Chip icon="people_outline" size={64} bg={TD.card} />
          <H size={19} style={{marginTop: 16}}>
            Pick a class
          </H>
        </div>
      )}
      {children}
    </div>
  );
};

const MARKS: Status[] = ['Punctual', 'Punctual', 'Late', 'Punctual', 'Absent'];
const marksAt = (f: number, times: number[]) => MARKS.map((m, i) => (f >= times[i] ? m : null));

// ---------------- scenes ----------------

const Intro: React.FC<{len: number}> = ({len}) => (
  <IntroCard len={len} kicker="TRIDETA · FOR TEACHERS" title="How to take attendance">
    <HomeScreen target="attendance" />
  </IntroCard>
);

const Home: React.FC<{len: number}> = ({len}) => {
  const f = useCurrentFrame();
  const tapAt = 160;
  const hl = ramp(f, 100, 120) * (1 - ramp(f, tapAt + 6, tapAt + 16));
  return (
    <Phone>
      <div style={{opacity: fade(f, len + 8)}}>
        <HomeScreen target="attendance" highlight={hl} />
      </div>
      <Tap x={200} y={HOME_Y.attendance} at={tapAt} show={[130, tapAt + 16]} />
    </Phone>
  );
};

const Lock: React.FC<{len: number}> = ({len}) => {
  const f = useCurrentFrame();
  const appear = ramp(f, 0, 12) * (1 - ramp(f, len - 10, len));
  const done = ramp(f, 100, 104);
  const pulse = f < 100 ? (Math.sin(f / 5) + 1) / 2 : 0;
  return (
    <Phone>
      <HomeScreen target="attendance" />
      <LockSheet appear={appear} done={done} pulse={pulse} message={LOCK_MSG} />
      <Tap x={195} y={624} at={92} show={[70, 112]} />
    </Phone>
  );
};

const CLASSES = ['BASIC 1', 'BASIC 2', 'BASIC 3', 'BASIC 4'];

const Pick: React.FC<{len: number}> = () => {
  const f = useCurrentFrame();
  const open = f >= 40 && f < 84;
  const chosen = f >= 84;
  return (
    <Phone>
      <div style={{opacity: ramp(f, 0, 8)}}>
        <RosterScreen classValue={chosen ? 'BASIC 2' : undefined} focusField={open} statuses={chosen ? [null, null, null, null, null] : undefined}>
          {open && <DropMenu top={FIELD_Y + 29 + 6} items={CLASSES} selected={f >= 70 ? 1 : -1} appear={ramp(f, 40, 48)} />}
        </RosterScreen>
      </div>
      <Tap x={195} y={FIELD_Y} at={36} />
      <Tap x={120} y={FIELD_Y + 29 + 6 + 8 + 48 + 24} at={78} />
    </Phone>
  );
};

const MARK_AT = [40, 78, 116, 154, 192];
const MarkScene: React.FC<{len: number}> = () => {
  const f = useCurrentFrame();
  const statuses = marksAt(f, MARK_AT);
  // The count is mentioned near the end of the line: make it glow then.
  const glow = ramp(f, 196, 206) * (1 - ramp(f, 270, 290));
  return (
    <>
      <Phone>
        <RosterScreen classValue="BASIC 2" statuses={statuses.slice(0, 4).concat([null])} countGlow={glow} />
        {MARK_AT.slice(0, 4).map((at, i) => (
          <Tap key={i} x={statusX(STATUSES.indexOf(MARKS[i] as never))} y={statusY(i)} at={at} />
        ))}
      </Phone>
    </>
  );
};

const SaveScene: React.FC<{len: number}> = () => {
  const f = useCurrentFrame();
  const all: Status[] = MARKS.slice(0, 4).concat(['Punctual']);
  // A correction: Daniel was late? No, he came on time. Change it, then save again.
  const fixed = f >= 196 ? all.map((s, i) => (i === 2 ? 'Punctual' : s)) : all;
  const p1 = f >= 60 && f < 66 ? 1 : 0;
  const p2 = f >= 236 && f < 242 ? 1 : 0;
  const snack = Math.max(ramp(f, 72, 82) * (1 - ramp(f, 150, 158)), ramp(f, 248, 258));
  return (
    <Phone>
      <RosterScreen classValue="BASIC 2" statuses={fixed} pressed={p1 || p2} />
      <Snack text="Attendance saved successfully!" appear={snack} bottom={90} />
      <Tap x={195} y={SAVE_Y} at={60} />
      <Tap x={statusX(0)} y={statusY(2)} at={196} />
      <Tap x={195} y={SAVE_Y} at={236} />
    </Phone>
  );
};

/** The camera view of the Scan QR tab, with a pupil's ID card held up. */
const Camera: React.FC<{f: number}> = ({f}) => {
  const card = ramp(f, 80, 110);
  const busy = f >= 126 && f < 146;
  return (
    <div
      style={{
        position: 'absolute',
        left: 20,
        right: 20,
        top: 192,
        bottom: 20,
        borderRadius: 32,
        overflow: 'hidden',
        background: 'radial-gradient(circle at 40% 35%, #5B5F66 0%, #2A2C31 60%, #17181B 100%)',
        opacity: ramp(f, 46, 56),
      }}
    >
      {/* ID card with a QR code */}
      <div
        style={{
          position: 'absolute',
          left: 175 - 105,
          top: 260 - 140 + (1 - card) * 300,
          width: 210,
          height: 280,
          borderRadius: 18,
          background: '#FFFFFF',
          transform: `rotate(${(1 - card) * 12 - 3}deg)`,
          boxShadow: '0 12px 30px rgba(0,0,0,0.4)',
          padding: 14,
          display: 'flex',
          flexDirection: 'column',
          alignItems: 'center',
        }}
      >
        <div style={{width: '100%', height: 30, borderRadius: 8, background: TD.info, marginBottom: 10}} />
        <Avatar name="Aisha" size={46} i={0} />
        <T size={13} weight={700} style={{marginTop: 6}}>
          AISHA BELLO
        </T>
        <Icon name="qr_code" size={110} style={{marginTop: 6}} />
      </div>
      {/* scan frame */}
      <div
        style={{
          position: 'absolute',
          left: 175 - 120,
          top: 260 - 120,
          width: 240,
          height: 240,
          borderRadius: 28,
          border: '3px solid #FFFFFF',
        }}
      />
      <div style={{position: 'absolute', bottom: 24, left: 0, right: 0, display: 'flex', justifyContent: 'center'}}>
        <div style={{background: 'rgba(0,0,0,0.54)', borderRadius: 20, padding: '10px 18px'}}>
          <T size={14.5} weight={600} color="#fff">
            {"Scan the QR on the student's ID card"}
          </T>
        </div>
      </div>
      {busy && (
        <div style={{position: 'absolute', inset: 0, background: 'rgba(0,0,0,0.54)', display: 'flex', alignItems: 'center', justifyContent: 'center'}}>
          <svg width={36} height={36} viewBox="0 0 24 24" style={{transform: `rotate(${f * 12}deg)`}}>
            <circle cx="12" cy="12" r="10" fill="none" stroke="#fff" strokeWidth="2.4" strokeDasharray="44 20" strokeLinecap="round" />
          </svg>
        </div>
      )}
    </div>
  );
};

/** TDialog asking how the scanned pupil came in. */
const StatusDialog: React.FC<{appear: number; savePressed: number}> = ({appear, savePressed}) => (
  <div style={{position: 'absolute', inset: 0, background: `rgba(0,0,0,${0.32 * appear})`, display: 'flex', alignItems: 'center', padding: 24}}>
    <div
      style={{
        background: TD.bg,
        borderRadius: 32,
        padding: '24px 20px 20px',
        width: '100%',
        opacity: appear,
        transform: `scale(${0.9 + 0.1 * appear})`,
        display: 'flex',
        flexDirection: 'column',
        alignItems: 'center',
      }}
    >
      <Chip icon="how_to_reg" size={56} bg={TD.card} />
      <H size={20} style={{marginTop: 14}}>
        Aisha Bello
      </H>
      <div style={{display: 'flex', flexWrap: 'wrap', gap: 8, justifyContent: 'center', marginTop: 16}}>
        {STATUSES.map((s) => (
          <Pill key={s} text={s} bg={s === 'Punctual' ? TD.mint : TD.card} icon={s === 'Punctual' ? 'check' : undefined} />
        ))}
      </div>
      <div style={{display: 'flex', gap: 10, width: '100%', marginTop: 20}}>
        <div style={{flex: 1, height: 52, borderRadius: 999, background: TD.card, display: 'flex', alignItems: 'center', justifyContent: 'center'}}>
          <T size={16} weight={600}>
            Cancel
          </T>
        </div>
        <div style={{flex: 1, transform: `scale(${1 - savePressed * 0.04})`}}>
          <div style={{height: 52, borderRadius: 999, background: TD.ink, display: 'flex', alignItems: 'center', justifyContent: 'center'}}>
            <T size={16} weight={600} color="#fff">
              Save
            </T>
          </div>
        </div>
      </div>
    </div>
  </div>
);

const ScanScene: React.FC<{len: number}> = () => {
  const f = useCurrentFrame();
  const tab = f >= 40 ? 1 : 0;
  const saveAt = 290;
  const dlg = ramp(f, 146, 158) * (1 - ramp(f, saveAt + 4, saveAt + 12));
  return (
    <Phone>
      <RosterScreen classValue="BASIC 2" tab={tab} statuses={MARKS.slice(0, 4).concat(['Punctual'])} />
      {tab === 1 && <Camera f={f} />}
      {dlg > 0 && <StatusDialog appear={dlg} savePressed={f >= saveAt && f < saveAt + 6 ? 1 : 0} />}
      <Snack text="Aisha marked Punctual" appear={ramp(f, saveAt + 12, saveAt + 22)} />
      <Tap x={280} y={SEG_Y} at={36} />
      <Tap x={281} y={524} at={saveAt} show={[saveAt - 22, saveAt + 12]} />
    </Phone>
  );
};

const Outro: React.FC<{len: number}> = ({len}) => (
  <OutroCard len={len} steps={['Choose the class', 'Mark each pupil', 'Tap Save attendance']}>
    <RosterScreen classValue="BASIC 2" statuses={MARKS.slice(0, 4).concat(['Punctual'])} />
  </OutroCard>
);

export const SCENES: SceneDef[] = [
  {id: 'intro', Screen: Intro},
  {id: 'home', caption: ['Step 1', 'Open My students'], Screen: Home},
  {id: 'lock', caption: ['Step 2', "Confirm it's you"], Screen: Lock},
  {id: 'pick', caption: ['Step 3', 'Choose your class'], Screen: Pick},
  {id: 'mark', caption: ['Step 4', 'Mark each pupil'], Screen: MarkScene},
  {id: 'save', caption: ['Step 5', 'Tap Save attendance'], Screen: SaveScene},
  {id: 'scan', caption: ['Tip', 'Scan ID cards instead'], Screen: ScanScene},
  {id: 'outro', extra: 40, Screen: Outro},
];

export const teacherAttendance = {
  id: 'teacher-attendance',
  scenes: SCENES,
  durations,
  script,
  frames: totalFrames(SCENES, durations, script),
};
