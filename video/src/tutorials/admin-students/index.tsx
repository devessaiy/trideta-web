// Admin: admit a new student (lib/screens/admin/student_management_screen.dart, student_admission_screen.dart).
import React from 'react';
import {useCurrentFrame} from 'remotion';
import durations from './durations.json';
import script from './script.json';
import {Snack, Tap, ramp} from '../../ui';
import {ADMIT_XY, AdminHome, AdmitForm, AdmitState, ClassSheet, StudentsScreen, adminNavXY} from '../../admin-screens';
import {Layer, blink, dots, pulse, typed} from '../../anim';
import {Intro as IntroCard, Outro as OutroCard, Phone, SceneDef, totalFrames} from '../../kit';

const Intro: React.FC<{len: number}> = ({len}) => (
  <IntroCard len={len} kicker="TRIDETA · FOR ADMINS" title="Admit a new student">
    <StudentsScreen />
  </IntroCard>
);

const Open: React.FC<{len: number}> = () => {
  const f = useCurrentFrame();
  const [nx, ny] = adminNavXY(1);
  const admitAt = 300;
  return (
    <Phone>
      <AdminHome />
      <Layer a={ramp(f, 40, 52)}>
        <StudentsScreen heroGlow={pulse(f, 70, 200)} admitGlow={pulse(f, 210, admitAt + 4)} />
      </Layer>
      <Layer a={ramp(f, admitAt + 8, admitAt + 20)}>
        <AdmitForm s={{}} />
      </Layer>
      <Tap x={nx} y={ny} at={34} />
      <Tap x={ADMIT_XY[0]} y={ADMIT_XY[1]} at={admitAt} />
    </Phone>
  );
};

const CLASS_Y = 337;
const Class: React.FC<{len: number}> = () => {
  const f = useCurrentFrame();
  const pickAt = 90;
  const sheet = ramp(f, 26, 38) * (1 - ramp(f, pickAt + 10, pickAt + 20));
  return (
    <Phone>
      <AdmitForm s={{cls: f >= pickAt + 10 ? 'BASIC 2' : ''}} classGlow={pulse(f, 4, 26)} idGlow={pulse(f, 130, 220)} />
      {sheet > 0 && <ClassSheet appear={sheet} picked={f >= pickAt ? 1 : undefined} />}
      <Tap x={195} y={CLASS_Y} at={20} />
      <Tap x={195} y={APP_SHEET_ROW(1)} at={pickAt} />
    </Phone>
  );
};
/** Rows of the class sheet: the sheet sits at the bottom of the screen. */
const APP_SHEET_ROW = (i: number) => 770 - 24 - 4 * 51 + 25 + i * 51;

const BIO_SCROLL = 250;
const Bio: React.FC<{len: number}> = () => {
  const f = useCurrentFrame();
  const scroll = BIO_SCROLL * ramp(f, 0, 22);
  const s: AdmitState = {
    cls: 'BASIC 2',
    first: typed('Amina', f, 34, 3),
    last: typed('Lawal', f, 82, 3),
    gender: f >= 150 ? 1 : 0,
    focus: f < 76 ? 'first' : f < 140 ? 'last' : undefined,
    caret: blink(f),
  };
  return (
    <Phone>
      <AdmitForm s={s} scroll={scroll} />
      <Tap x={195} y={BIO_FIRST_Y} at={28} />
      <Tap x={195} y={BIO_FIRST_Y + 2 * 66} at={76} />
      <Tap x={290} y={BIO_GENDER_Y} at={146} />
    </Phone>
  );
};
const BIO_FIRST_Y = 294;
const BIO_GENDER_Y = 580;

const PARENT_SCROLL = 700;
const Parent: React.FC<{len: number}> = () => {
  const f = useCurrentFrame();
  const scroll = BIO_SCROLL + (PARENT_SCROLL - BIO_SCROLL) * ramp(f, 0, 24);
  const s: AdmitState = {
    cls: 'BASIC 2',
    first: 'Amina',
    last: 'Lawal',
    gender: 1,
    parent: typed('Musa Lawal', f, 40, 2.5),
    phone: typed('08031234567', f, 110, 2.5),
    pwd: dots('sunrise26', f, 190),
    pwd2: dots('sunrise26', f, 240),
    focus: f < 104 ? 'parent' : f < 184 ? 'phone' : f < 234 ? 'pwd' : 'pwd2',
    caret: blink(f),
  };
  return (
    <Phone>
      <AdmitForm s={s} scroll={scroll} />
      <Tap x={195} y={324} at={34} />
      <Tap x={195} y={394} at={104} />
      <Tap x={195} y={487} at={184} />
      <Tap x={195} y={557} at={234} />
    </Phone>
  );
};

const SAVE_SCROLL = 760;
const Save: React.FC<{len: number}> = () => {
  const f = useCurrentFrame();
  const scroll = PARENT_SCROLL + (SAVE_SCROLL - PARENT_SCROLL) * ramp(f, 0, 20);
  const saveAt = 40;
  const done = ramp(f, saveAt + 30, saveAt + 44);
  return (
    <Phone>
      <AdmitForm
        s={{cls: 'BASIC 2', first: 'Amina', last: 'Lawal', gender: 1, parent: 'Musa Lawal', phone: '08031234567', pwd: '•••••••••', pwd2: '•••••••••', pressed: f >= saveAt && f < saveAt + 8 ? 1 : 0}}
        scroll={scroll}
      />
      <Layer a={done} slide={false}>
        <StudentsScreen />
      </Layer>
      <Snack text="Student SMS/2026/0249 has been registered." appear={ramp(f, saveAt + 36, saveAt + 48) * (1 - ramp(f, 230, 244))} bottom={100} />
      <Snack text="Parent account found: linked as a sibling." appear={ramp(f, 246, 258)} bottom={100} />
      <Tap x={195} y={SAVE_BTN_Y} at={saveAt} />
    </Phone>
  );
};
const SAVE_BTN_Y = 595;

const Outro: React.FC<{len: number}> = ({len}) => (
  <OutroCard len={len} steps={['Tap Students', 'Tap Admit student', 'Fill in the form and save']}>
    <StudentsScreen />
  </OutroCard>
);

export const SCENES: SceneDef[] = [
  {id: 'intro', Screen: Intro},
  {id: 'open', caption: ['Step 1', 'Open Students'], Screen: Open},
  {id: 'class', caption: ['Step 2', 'Choose the class'], Screen: Class},
  {id: 'bio', caption: ['Step 3', "Student's details"], Screen: Bio},
  {id: 'parent', caption: ['Step 4', 'Add the parent'], Screen: Parent},
  {id: 'save', caption: ['Step 5', 'Admit student'], Screen: Save},
  {id: 'outro', extra: 40, Screen: Outro},
];

export const adminStudents = {id: 'admin-students', scenes: SCENES, durations, script, frames: totalFrames(SCENES, durations, script)};
