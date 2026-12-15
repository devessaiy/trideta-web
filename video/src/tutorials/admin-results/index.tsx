// Admin: compute and publish results, then print report cards
// (lib/screens/admin/master_broadsheet_screen.dart, report_card_screen.dart).
import React from 'react';
import {useCurrentFrame} from 'remotion';
import durations from './durations.json';
import script from './script.json';
import {Icon, Snack, Tap, ramp} from '../../ui';
import {AdminHome, BroadsheetScreen, ClassSheet, ConfirmDialog, PUBLISH_BTN_Y, ReportCardsScreen, adminTileY, CARD_ROW_Y} from '../../admin-screens';
import {ReportPreview} from '../../parent-screens';
import {Layer, pulse} from '../../anim';
import {Callout, Intro as IntroCard, Outro as OutroCard, Phone, SceneDef, totalFrames} from '../../kit';

const HOME_SCROLL = 260;

const Intro: React.FC<{len: number}> = ({len}) => (
  <IntroCard len={len} kicker="TRIDETA · FOR ADMINS" title="Publish results">
    <BroadsheetScreen picked />
  </IntroCard>
);

const Open: React.FC<{len: number}> = () => {
  const f = useCurrentFrame();
  const scroll = HOME_SCROLL * ramp(f, 10, 40);
  const tileAt = 110;
  const classAt = 170;
  const pickAt = 220;
  const sheet = ramp(f, classAt + 6, classAt + 18) * (1 - ramp(f, pickAt + 10, pickAt + 20));
  return (
    <Phone>
      <AdminHome scroll={scroll} glow="broadsheet" on={pulse(f, 44, tileAt + 4)} />
      <Layer a={ramp(f, tileAt + 8, tileAt + 20)}>
        <BroadsheetScreen picked={f >= pickAt + 10} />
      </Layer>
      {sheet > 0 && <ClassSheet appear={sheet} picked={f >= pickAt ? 1 : undefined} />}
      <Tap x={195} y={adminTileY('broadsheet') - HOME_SCROLL} at={tileAt} />
      <Tap x={195} y={CLASS_FIELD_Y} at={classAt} />
      <Tap x={195} y={SHEET_ROW(1)} at={pickAt} />
    </Phone>
  );
};
const CLASS_FIELD_Y = 130;
const SHEET_ROW = (i: number) => 770 - 24 - 4 * 51 + 25 + i * 51;

const Sheet: React.FC<{len: number}> = () => {
  const f = useCurrentFrame();
  return (
    <Phone>
      <BroadsheetScreen picked tableGlow={pulse(f, 20, 220)} />
    </Phone>
  );
};

const MSG = "This works out each student's total, average and class position, then publishes the results to report cards and parents. After publishing, nobody can change this class's scores for this term.";
const Publish: React.FC<{len: number}> = () => {
  const f = useCurrentFrame();
  const tapAt = 110;
  return (
    <Phone>
      <BroadsheetScreen picked btnGlow={pulse(f, 30, tapAt + 4)} pressed={f >= tapAt && f < tapAt + 6 ? 1 : 0} />
      <ConfirmDialog appear={ramp(f, tapAt + 8, tapAt + 20)} icon="lock" title="Compute and publish?" message={MSG} ok="Compute and publish" danger />
      <Tap x={195} y={PUBLISH_BTN_Y} at={tapAt} />
    </Phone>
  );
};

const Lock: React.FC<{len: number}> = () => {
  const f = useCurrentFrame();
  const okAt = 40;
  const dialog = 1 - ramp(f, okAt + 6, okAt + 16);
  const done = f >= okAt + 10;
  return (
    <>
      <Phone>
        <BroadsheetScreen picked published={done} btnGlow={pulse(f, okAt + 20, 200)} />
        <ConfirmDialog appear={dialog} icon="lock" title="Compute and publish?" message={MSG} ok="Compute and publish" danger pressed={f >= okAt && f < okAt + 6 ? 1 : 0} />
        <Snack text="Results published. Scores for this class and term are now locked." appear={ramp(f, okAt + 16, okAt + 28) * (1 - ramp(f, 186, 198))} bottom={90} />
        <Tap x={258} y={OK_Y} at={okAt} />
      </Phone>
      <Callout x={150} y={1500} a={ramp(f, 200, 214)} text="Published results are locked for the term." icon={<Icon name="lock" size={38} color="#4ADE80" />} />
    </>
  );
};
const OK_Y = 483;

const Cards: React.FC<{len: number}> = () => {
  const f = useCurrentFrame();
  const scroll = HOME_SCROLL + 160 * ramp(f, 14, 40);
  const tileAt = 80;
  const rowAt = 170;
  const doc = ramp(f, rowAt + 8, rowAt + 20) * (1 - ramp(f, 260, 272));
  return (
    <Phone>
      <AdminHome scroll={scroll} glow="cards" on={pulse(f, 40, tileAt + 4)} />
      <Layer a={ramp(f, tileAt + 8, tileAt + 20)}>
        <ReportCardsScreen rowGlow={pulse(f, 110, rowAt + 4)} downloadGlow={pulse(f, 276, 340)} />
      </Layer>
      <Layer a={doc}>
        <ReportPreview />
      </Layer>
      <Tap x={195} y={adminTileY('cards') - HOME_SCROLL - 160} at={tileAt} />
      <Tap x={195} y={CARD_ROW_Y(0)} at={rowAt} />
    </Phone>
  );
};

const Outro: React.FC<{len: number}> = ({len}) => (
  <OutroCard len={len} steps={['Check the broadsheet', 'Compute and publish', 'Print the report cards']}>
    <BroadsheetScreen picked published />
  </OutroCard>
);

export const SCENES: SceneDef[] = [
  {id: 'intro', Screen: Intro},
  {id: 'open', caption: ['Step 1', 'Open the broadsheet'], Screen: Open},
  {id: 'sheet', caption: ['Step 2', 'Check the results'], Screen: Sheet},
  {id: 'publish', caption: ['Step 3', 'Compute and publish'], Screen: Publish},
  {id: 'lock', caption: ['Good to know', 'Publishing locks scores'], Screen: Lock},
  {id: 'cards', caption: ['Step 4', 'Print report cards'], Screen: Cards},
  {id: 'outro', extra: 40, Screen: Outro},
];

export const adminResults = {id: 'admin-results', scenes: SCENES, durations, script, frames: totalFrames(SCENES, durations, script)};
