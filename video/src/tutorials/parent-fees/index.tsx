// Parent: fees and receipts (parent_child_detail_screen.dart Finances tab, receipt_detail_view.dart).
import React from 'react';
import {useCurrentFrame} from 'remotion';
import durations from './durations.json';
import script from './script.json';
import {Tap, ramp} from '../../ui';
import {TD} from '../../theme';
import {CHILDREN, ContactSheet, ParentHome, REC_CONTENT, REC_TAB_X, REC_TAB_Y, ReceiptScreen, RecordsScreen, Ring, WARD_SUPPORT, WARD_TOP, WardsScreen, navXY} from '../../parent-screens';
import {Intro as IntroCard, Outro as OutroCard, Phone, SceneDef, totalFrames} from '../../kit';

const pulse = (f: number, a: number, b: number) => ramp(f, a, a + 10) * (1 - ramp(f, b - 10, b));
const Layer: React.FC<{a: number; children: React.ReactNode}> = ({a, children}) =>
  a <= 0 ? null : <div style={{position: 'absolute', inset: 0, background: TD.bg, opacity: a, transform: `translateX(${(1 - a) * 40}px)`}}>{children}</div>;
const RECEIPT_Y = REC_CONTENT + 152 + 8 + 43 + 38;

const Intro: React.FC<{len: number}> = ({len}) => (
  <IntroCard len={len} kicker="TRIDETA · FOR PARENTS" title="Fees and receipts">
    <WardsScreen />
  </IntroCard>
);

const Open: React.FC<{len: number}> = () => {
  const f = useCurrentFrame();
  const [nx, ny] = navXY(1);
  const tab = f >= 156 ? 1 : 0;
  return (
    <Phone>
      <ParentHome />
      <Layer a={ramp(f, 30, 40)}>
        <WardsScreen />
      </Layer>
      <Layer a={ramp(f, 96, 108)}>
        <RecordsScreen child={CHILDREN[1]} tab={tab} />
      </Layer>
      <Tap x={nx} y={ny} at={24} />
      <Tap x={195} y={WARD_TOP(1) + 50} at={88} />
      <Tap x={REC_TAB_X[1]} y={REC_TAB_Y} at={150} />
    </Phone>
  );
};

const Balance: React.FC<{len: number}> = () => {
  const f = useCurrentFrame();
  const paid = ramp(f, 206, 220);
  return (
    <Phone>
      <RecordsScreen child={CHILDREN[1]} tab={1} balanceGlow={pulse(f, 14, 200)} />
      <Layer a={paid}>
        <RecordsScreen child={CHILDREN[0]} tab={1} balanceGlow={pulse(f, 220, 330)} />
      </Layer>
    </Phone>
  );
};

const History: React.FC<{len: number}> = () => {
  const f = useCurrentFrame();
  return (
    <Phone>
      <RecordsScreen tab={1} receiptsGlow={pulse(f, 20, 230)} />
    </Phone>
  );
};

const Receipt: React.FC<{len: number}> = () => {
  const f = useCurrentFrame();
  const pressed = f >= 150 && f < 158 ? 'image' : f >= 196 && f < 204 ? 'pdf' : undefined;
  return (
    <Phone>
      <RecordsScreen tab={1} />
      <Layer a={ramp(f, 34, 46)}>
        <ReceiptScreen pressed={pressed} />
      </Layer>
      <Tap x={195} y={RECEIPT_Y} at={26} />
      <Tap x={105} y={726} at={150} />
      <Tap x={285} y={726} at={196} />
    </Phone>
  );
};

const Contact: React.FC<{len: number}> = () => {
  const f = useCurrentFrame();
  const [sx, sy] = WARD_SUPPORT(0);
  const tapAt = 150;
  return (
    <Phone>
      <WardsScreen />
      <Ring on={pulse(f, 90, tapAt + 4)} x={sx - 24} y={sy - 24} w={48} h={48} r={24} />
      <ContactSheet appear={ramp(f, tapAt + 6, tapAt + 20)} />
      <Tap x={sx} y={sy} at={tapAt} />
    </Phone>
  );
};

const Outro: React.FC<{len: number}> = ({len}) => (
  <OutroCard len={len} steps={['Open your child', 'Tap Finances', 'Tap a payment for its receipt']}>
    <RecordsScreen tab={1} />
  </OutroCard>
);

export const SCENES: SceneDef[] = [
  {id: 'intro', Screen: Intro},
  {id: 'open', caption: ['Step 1', 'Open Finances'], Screen: Open},
  {id: 'balance', caption: ['Step 2', 'See what is owed'], Screen: Balance},
  {id: 'history', caption: ['Step 3', 'Payment history'], Screen: History},
  {id: 'receipt', caption: ['Step 4', 'Open a receipt'], Screen: Receipt},
  {id: 'contact', caption: ['Tip', 'Contact the school'], Screen: Contact},
  {id: 'outro', extra: 40, Screen: Outro},
];

export const parentFees = {id: 'parent-fees', scenes: SCENES, durations, script, frames: totalFrames(SCENES, durations, script)};
