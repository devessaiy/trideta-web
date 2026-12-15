// Parent: results, attendance and report sheets (lib/screens/parent/parent_child_detail_screen.dart).
import React from 'react';
import {useCurrentFrame} from 'remotion';
import durations from './durations.json';
import script from './script.json';
import {Icon, Tap, ramp} from '../../ui';
import {TD} from '../../theme';
import {CHILDREN, ParentHome, RecordsScreen, ReportPreview, Ring, WARD_TOP, WardsScreen, navXY} from '../../parent-screens';
import {Callout, Intro as IntroCard, Outro as OutroCard, Phone, SceneDef, totalFrames} from '../../kit';

const slideIn = (f: number) => {
  const a = ramp(f, 0, 12);
  return {position: 'absolute' as const, inset: 0, background: TD.bg, opacity: a, transform: `translateX(${(1 - a) * 40}px)`};
};
const pulse = (f: number, a: number, b: number) => ramp(f, a, a + 10) * (1 - ramp(f, b - 10, b));

const Intro: React.FC<{len: number}> = ({len}) => (
  <IntroCard len={len} kicker="TRIDETA · FOR PARENTS" title="Your child's results">
    <ParentHome />
  </IntroCard>
);

const Home: React.FC<{len: number}> = () => {
  const f = useCurrentFrame();
  const [nx, ny] = navXY(1);
  return (
    <Phone>
      <ParentHome />
      <Ring on={pulse(f, 20, 120)} x={20} y={270} w={350} h={106} />
      <Tap x={nx} y={ny} at={236} />
    </Phone>
  );
};

const Wards: React.FC<{len: number}> = () => {
  const f = useCurrentFrame();
  return (
    <Phone>
      <div style={slideIn(f)}>
        <WardsScreen glows={[pulse(f, 14, 70)]} statGlow={pulse(f, 76, 190)} />
      </div>
      <Tap x={195} y={WARD_TOP(0) + 50} at={214} />
    </Phone>
  );
};

const Stats: React.FC<{len: number}> = () => {
  const f = useCurrentFrame();
  return (
    <Phone>
      <div style={slideIn(f)}>
        <RecordsScreen tab={0} statsGlow={pulse(f, 70, 230)} />
      </div>
    </Phone>
  );
};

const Grades: React.FC<{len: number}> = () => {
  const f = useCurrentFrame();
  return (
    <Phone>
      <RecordsScreen tab={0} scroll={170 * ramp(f, 4, 30)} gradesGlow={pulse(f, 24, 170)} />
    </Phone>
  );
};

const Report: React.FC<{len: number}> = () => {
  const f = useCurrentFrame();
  const scroll = 170 + 160 * ramp(f, 0, 24);
  const tapAt = 110;
  const doc = ramp(f, tapAt + 8, tapAt + 22);
  return (
    <Phone>
      <RecordsScreen tab={0} scroll={scroll} reportGlow={pulse(f, 30, tapAt + 6)} />
      {doc > 0 && (
        <div style={{position: 'absolute', inset: 0, opacity: doc, transform: `translateX(${(1 - doc) * 40}px)`}}>
          <ReportPreview />
        </div>
      )}
      <Tap x={195} y={662} at={tapAt} />
    </Phone>
  );
};

const Locked: React.FC<{len: number}> = () => {
  const f = useCurrentFrame();
  const c = ramp(f, 150, 164);
  return (
    <>
      <Phone>
        <div style={slideIn(f)}>
          <RecordsScreen child={CHILDREN[1]} tab={0} locked lockGlow={pulse(f, 40, 290)} />
        </div>
      </Phone>
      <Callout x={150} y={560} a={c} text="Once the school records the payment, they appear." icon={<Icon name="lock_open" size={38} color="#4ADE80" />} />
    </>
  );
};

const Outro: React.FC<{len: number}> = ({len}) => (
  <OutroCard len={len} steps={['Tap Wards', 'Choose your child', 'Look at Academics']}>
    <RecordsScreen tab={0} />
  </OutroCard>
);

export const SCENES: SceneDef[] = [
  {id: 'intro', Screen: Intro},
  {id: 'home', caption: ['Step 1', 'Tap Wards'], Screen: Home},
  {id: 'wards', caption: ['Step 2', 'Choose your child'], Screen: Wards},
  {id: 'stats', caption: ['Step 3', 'Attendance and average'], Screen: Stats},
  {id: 'grades', caption: ['Step 3', 'Every subject'], Screen: Grades},
  {id: 'report', caption: ['Step 4', 'Open the report sheet'], Screen: Report},
  {id: 'locked', caption: ['Good to know', 'Fees owed? Results wait'], Screen: Locked},
  {id: 'outro', extra: 40, Screen: Outro},
];

export const parentResults = {id: 'parent-results', scenes: SCENES, durations, script, frames: totalFrames(SCENES, durations, script)};
