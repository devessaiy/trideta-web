// Admin: send an alert, and remind parents who owe (lib/screens/admin/alerts_screen.dart, 2.2.7: alerts are in-app only).
import React from 'react';
import {useCurrentFrame} from 'remotion';
import durations from './durations.json';
import script from './script.json';
import {Snack, Tap, ramp} from '../../ui';
import {AdminHome, AlertsScreen, AudienceMenu, ConfirmDialog, NEW_ALERT_XY, NewAlertSheet, REMIND_Y, adminNavXY} from '../../admin-screens';
import {Layer, blink, pulse, typed} from '../../anim';
import {Intro as IntroCard, Outro as OutroCard, Phone, SceneDef, totalFrames} from '../../kit';

// Positions inside the New alert sheet (it sits at the bottom of the screen).
const WHO_Y = 482;
const MENU_TOP = 512;
const MENU_ROW = (i: number) => MENU_TOP + 25 + i * 50;
const TITLE_Y = 548;
const MSG_Y = 632;
const POST_Y = 720;

const Intro: React.FC<{len: number}> = ({len}) => (
  <IntroCard len={len} kicker="TRIDETA · FOR ADMINS" title="Send an alert">
    <AlertsScreen />
  </IntroCard>
);

const Open: React.FC<{len: number}> = () => {
  const f = useCurrentFrame();
  const [nx, ny] = adminNavXY(2);
  const newAt = 120;
  return (
    <Phone>
      <AdminHome />
      <Layer a={ramp(f, 30, 42)}>
        <AlertsScreen newGlow={pulse(f, 56, newAt + 4)} />
      </Layer>
      <NewAlertSheet appear={ramp(f, newAt + 8, newAt + 20)} who={0} title="" msg="" />
      <Tap x={nx} y={ny} at={22} />
      <Tap x={NEW_ALERT_XY[0]} y={NEW_ALERT_XY[1]} at={newAt} />
    </Phone>
  );
};

const Who: React.FC<{len: number}> = () => {
  const f = useCurrentFrame();
  const openAt = 40;
  const pickAt = 150;
  const menu = ramp(f, openAt + 4, openAt + 14) * (1 - ramp(f, pickAt + 8, pickAt + 16));
  return (
    <Phone>
      <AlertsScreen />
      <NewAlertSheet appear={1} who={f >= pickAt + 8 ? 1 : 0} whoGlow={pulse(f, 10, openAt) + pulse(f, pickAt + 16, 340)} focus={menu > 0 ? 'who' : undefined} title="" msg="" />
      <AudienceMenu appear={menu} top={MENU_TOP} picked={f >= pickAt ? 1 : 0} />
      <Tap x={195} y={WHO_Y} at={openAt} />
      <Tap x={195} y={MENU_ROW(1)} at={pickAt} />
    </Phone>
  );
};

const TITLE = 'Resumption date';
const MSG = 'School resumes on Monday 2 November. Please be on time.';
const Write: React.FC<{len: number}> = () => {
  const f = useCurrentFrame();
  return (
    <Phone>
      <AlertsScreen />
      <NewAlertSheet appear={1} who={1} title={typed(TITLE, f, 14, 1.6)} msg={typed(MSG, f, 54, 1.3)} focus={f < 50 ? 'title' : 'msg'} caret={blink(f)} />
      <Tap x={195} y={TITLE_Y} at={8} />
      <Tap x={195} y={MSG_Y} at={48} />
    </Phone>
  );
};

const Post: React.FC<{len: number}> = () => {
  const f = useCurrentFrame();
  const postAt = 40;
  const sheet = 1 - ramp(f, postAt + 8, postAt + 20);
  return (
    <Phone>
      <AlertsScreen fresh={ramp(f, postAt + 18, postAt + 30)} />
      {sheet > 0 && <NewAlertSheet appear={sheet} who={1} title={TITLE} msg={MSG} pressed={f >= postAt && f < postAt + 6 ? 1 : 0} />}
      <Snack text="Alert posted. Your alert has been sent." appear={ramp(f, postAt + 22, postAt + 34)} bottom={100} />
      <Tap x={195} y={POST_Y} at={postAt} />
    </Phone>
  );
};

const Debtors: React.FC<{len: number}> = () => {
  const f = useCurrentFrame();
  const tapAt = 170;
  const sendAt = 320;
  const dialog = ramp(f, tapAt + 8, tapAt + 20) * (1 - ramp(f, sendAt + 6, sendAt + 16));
  return (
    <Phone>
      <AlertsScreen fresh={1} remindGlow={pulse(f, 30, tapAt + 4)} remindPressed={f >= tapAt && f < tapAt + 6 ? 1 : 0} />
      <ConfirmDialog
        appear={dialog}
        icon="notifications_active"
        title="Remind parents who owe"
        message="Trideta works out every student's balance. Only parents with an outstanding balance for First Term, 2026/2027 get this alert, in the app and as a phone notification."
        ok="Send reminder"
        pressed={f >= sendAt && f < sendAt + 6 ? 1 : 0}
      />
      <Snack text="Reminders sent to parents who still owe." appear={ramp(f, sendAt + 14, sendAt + 26)} bottom={100} />
      <Tap x={195} y={REMIND_Y} at={tapAt} />
      <Tap x={258} y={DIALOG_OK_Y} at={sendAt} />
    </Phone>
  );
};
const DIALOG_OK_Y = 470;

const Outro: React.FC<{len: number}> = ({len}) => (
  <OutroCard len={len} steps={['Tap Alerts, then the plus button', 'Choose who gets it', 'Write it and post']}>
    <AlertsScreen fresh={1} />
  </OutroCard>
);

export const SCENES: SceneDef[] = [
  {id: 'intro', Screen: Intro},
  {id: 'open', caption: ['Step 1', 'Start a new alert'], Screen: Open},
  {id: 'who', caption: ['Step 2', 'Choose who gets it'], Screen: Who},
  {id: 'write', caption: ['Step 3', 'Write the alert'], Screen: Write},
  {id: 'post', caption: ['Step 4', 'Post it'], Screen: Post},
  {id: 'debtors', caption: ['Tip', 'Remind parents who owe'], Screen: Debtors},
  {id: 'outro', extra: 40, Screen: Outro},
];

export const adminAlerts = {id: 'admin-alerts', scenes: SCENES, durations, script, frames: totalFrames(SCENES, durations, script)};
