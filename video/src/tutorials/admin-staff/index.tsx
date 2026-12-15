// Admin: add a teacher or other staff member (lib/screens/admin/staff_directory_screen.dart, add_staff_screen.dart).
import React from 'react';
import {useCurrentFrame} from 'remotion';
import durations from './durations.json';
import script from './script.json';
import {Snack, Tap, ramp} from '../../ui';
import {ADD_STAFF_Y, AddStaffForm, AdminHome, StaffScreen, StaffState, adminTileY} from '../../admin-screens';
import {Layer, blink, dots, pulse, typed} from '../../anim';
import {Intro as IntroCard, Outro as OutroCard, Phone, SceneDef, totalFrames} from '../../kit';

const Intro: React.FC<{len: number}> = ({len}) => (
  <IntroCard len={len} kicker="TRIDETA · FOR ADMINS" title="Add a staff member">
    <StaffScreen />
  </IntroCard>
);

const Open: React.FC<{len: number}> = () => {
  const f = useCurrentFrame();
  const tileAt = 80;
  const addAt = 196;
  return (
    <Phone>
      <AdminHome glow="staff" on={pulse(f, 10, tileAt + 4)} />
      <Layer a={ramp(f, tileAt + 8, tileAt + 20)}>
        <StaffScreen addGlow={pulse(f, 130, addAt + 4)} />
      </Layer>
      <Layer a={ramp(f, addAt + 8, addAt + 20)}>
        <AddStaffForm s={{}} />
      </Layer>
      <Tap x={195} y={adminTileY('staff')} at={tileAt} />
      <Tap x={195} y={ADD_STAFF_Y} at={addAt} />
    </Phone>
  );
};

const ROLE_Y = 300;
const TITLE_Y = 370;
const Role: React.FC<{len: number}> = () => {
  const f = useCurrentFrame();
  const s: StaffState = {role: 0, title: typed('Class teacher, BASIC 2', f, 196, 2), focus: f >= 190 ? 'title' : undefined, caret: blink(f)};
  return (
    <Phone>
      <AddStaffForm s={s} roleGlow={pulse(f, 20, 180)} />
      <Tap x={92} y={ROLE_Y} at={50} />
      <Tap x={195} y={TITLE_Y} at={190} />
    </Phone>
  );
};

const DET_SCROLL = 170;
const Details: React.FC<{len: number}> = () => {
  const f = useCurrentFrame();
  const scroll = DET_SCROLL * ramp(f, 0, 16);
  const s: StaffState = {
    role: 0,
    title: 'Class teacher, BASIC 2',
    first: typed('Kemi', f, 22, 2),
    last: typed('Adeyemi', f, 46, 2),
    phone: typed('08025550123', f, 78, 1.6),
    focus: f < 42 ? 'first' : f < 74 ? 'last' : 'phone',
    caret: blink(f),
  };
  return (
    <Phone>
      <AddStaffForm s={s} scroll={scroll} />
      <Tap x={195} y={DET_FIRST_Y} at={18} />
      <Tap x={195} y={DET_FIRST_Y + 66} at={42} />
      <Tap x={195} y={DET_FIRST_Y + 132} at={74} />
    </Phone>
  );
};
const DET_FIRST_Y = 330;

const SIGN_SCROLL = 420;
const Signin: React.FC<{len: number}> = () => {
  const f = useCurrentFrame();
  const scroll = DET_SCROLL + (SIGN_SCROLL - DET_SCROLL) * ramp(f, 0, 22);
  const s: StaffState = {
    role: 0,
    title: 'Class teacher, BASIC 2',
    first: 'Kemi',
    last: 'Adeyemi',
    phone: '08025550123',
    email: typed('kemi.adeyemi@sunrise.example', f, 36, 1.6),
    pwd: dots('Sunrise2026', f, 120, 2.5),
    pwd2: dots('Sunrise2026', f, 180, 2.5),
    focus: f < 114 ? 'email' : f < 174 ? 'pwd' : 'pwd2',
    caret: blink(f),
  };
  return (
    <Phone>
      <AddStaffForm s={s} scroll={scroll} />
      <Tap x={195} y={SIGN_EMAIL_Y} at={30} />
      <Tap x={195} y={SIGN_EMAIL_Y + 66} at={114} />
      <Tap x={195} y={SIGN_EMAIL_Y + 132} at={174} />
    </Phone>
  );
};
const SIGN_EMAIL_Y = 380;

const Save: React.FC<{len: number}> = () => {
  const f = useCurrentFrame();
  const saveAt = 30;
  return (
    <Phone>
      <AddStaffForm
        s={{role: 0, title: 'Class teacher, BASIC 2', first: 'Kemi', last: 'Adeyemi', phone: '08025550123', email: 'kemi.adeyemi@sunrise.example', pwd: '•••••••••••', pwd2: '•••••••••••', pressed: f >= saveAt && f < saveAt + 8 ? 1 : 0}}
        scroll={SIGN_SCROLL}
      />
      <Layer a={ramp(f, saveAt + 30, saveAt + 44)} slide={false}>
        <StaffScreen />
      </Layer>
      <Snack text="Staff Added: Kemi Adeyemi can now sign in." appear={ramp(f, saveAt + 36, saveAt + 48)} bottom={40} />
      <Tap x={195} y={SAVE_Y} at={saveAt} />
    </Phone>
  );
};
const SAVE_Y = 561;

const Outro: React.FC<{len: number}> = ({len}) => (
  <OutroCard len={len} steps={['Open Staff Directory', 'Tap Add a staff member', 'Fill in their details and save']}>
    <StaffScreen />
  </OutroCard>
);

export const SCENES: SceneDef[] = [
  {id: 'intro', Screen: Intro},
  {id: 'open', caption: ['Step 1', 'Open Staff Directory'], Screen: Open},
  {id: 'role', caption: ['Step 2', 'Choose their role'], Screen: Role},
  {id: 'details', caption: ['Step 3', 'Name and phone'], Screen: Details},
  {id: 'signin', caption: ['Step 4', 'Email and password'], Screen: Signin},
  {id: 'save', caption: ['Step 5', 'Add staff'], Screen: Save},
  {id: 'outro', extra: 40, Screen: Outro},
];

export const adminStaff = {id: 'admin-staff', scenes: SCENES, durations, script, frames: totalFrames(SCENES, durations, script)};
