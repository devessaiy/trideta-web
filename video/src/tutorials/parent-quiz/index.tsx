// Parent: the child's practice quizzes (lib/screens/parent/quiz/child_quiz_screens.dart) and quiz-star consent.
import React from 'react';
import {useCurrentFrame} from 'remotion';
import durations from './durations.json';
import script from './script.json';
import {Tap, ramp} from '../../ui';
import {TD} from '../../theme';
import {
  CHILD_QUIZ_Y,
  ChildHome,
  ConsentScreen,
  NEXT_Y,
  ParentHome,
  OPTION_Y,
  PROFILES,
  ParentProfile,
  PinSheet,
  ProfilesScreen,
  QUIZ_ROW_Y,
  QuizHub,
  QuizResult,
  QuizTake,
  TILE_XY,
  navXY,
  pinKeyXY,
} from '../../parent-screens';
import {Intro as IntroCard, Outro as OutroCard, Phone, SceneDef, totalFrames} from '../../kit';

const pulse = (f: number, a: number, b: number) => ramp(f, a, a + 10) * (1 - ramp(f, b - 10, b));
const Layer: React.FC<{a: number; children: React.ReactNode}> = ({a, children}) =>
  a <= 0 ? null : <div style={{position: 'absolute', inset: 0, background: TD.bg, opacity: a, transform: `translateX(${(1 - a) * 40}px)`}}>{children}</div>;

const Intro: React.FC<{len: number}> = ({len}) => (
  <IntroCard len={len} kicker="TRIDETA · FOR PARENTS" title="Practice quizzes">
    <QuizHub />
  </IntroCard>
);

const KID_PIN = ['1', '4', '7', '9'];
const Open: React.FC<{len: number}> = () => {
  const f = useCurrentFrame();
  const [x, y] = TILE_XY(1);
  const tapAt = 40;
  const filled = KID_PIN.filter((_, i) => f >= 80 + i * 12).length;
  const down = KID_PIN.find((_, i) => f >= 80 + i * 12 && f < 85 + i * 12);
  const sheet = ramp(f, tapAt + 6, tapAt + 18) * (1 - ramp(f, 140, 150));
  return (
    <Phone>
      <ProfilesScreen profiles={PROFILES} glows={[0, pulse(f, 6, tapAt + 4)]} />
      {sheet > 0 && <PinSheet appear={sheet} title="Enter Aisha's PIN" filled={filled} pressed={down} below="Forgot PIN?" />}
      <Layer a={ramp(f, 146, 160)}>
        <ChildHome />
      </Layer>
      <Tap x={x} y={y} at={tapAt} />
      {KID_PIN.map((k, i) => {
        const [kx, ky] = pinKeyXY(k);
        return <Tap key={i} x={kx} y={ky} at={80 + i * 12} show={[74 + i * 12, 88 + i * 12]} />;
      })}
    </Phone>
  );
};

const Home: React.FC<{len: number}> = () => {
  const f = useCurrentFrame();
  const tapAt = 190;
  return (
    <Phone>
      <ChildHome quizGlow={pulse(f, 60, tapAt + 4)} />
      <Layer a={ramp(f, tapAt + 8, tapAt + 20)}>
        <QuizHub />
      </Layer>
      <Tap x={195} y={CHILD_QUIZ_Y} at={tapAt} />
    </Phone>
  );
};

const List: React.FC<{len: number}> = () => {
  const f = useCurrentFrame();
  return (
    <Phone>
      <QuizHub listGlow={pulse(f, 10, 140)} newGlow={pulse(f, 150, 260)} />
    </Phone>
  );
};

const Take: React.FC<{len: number}> = () => {
  const f = useCurrentFrame();
  // 0: tap quiz → q1; pick A at 90, Next at 130 → q2 (of 2 shown as last: "5 of 5"), pick C at 200, Finish at 270.
  const quiz = ramp(f, 30, 42);
  const q2 = f >= 140;
  const sel = q2 ? (f >= 200 ? 2 : undefined) : f >= 90 ? 0 : undefined;
  const pressedNext = (f >= 130 && f < 136) || (f >= 270 && f < 276) ? 1 : 0;
  return (
    <Phone>
      <QuizHub />
      <Layer a={quiz}>
        {q2 ? <QuizTake index={4} total={5} selected={sel} last pressedNext={pressedNext} /> : <QuizTake index={0} total={5} selected={sel} pressedNext={pressedNext} />}
      </Layer>
      <Tap x={195} y={QUIZ_ROW_Y(0)} at={22} />
      <Tap x={195} y={OPTION_Y(0)} at={90} />
      <Tap x={240} y={NEXT_Y} at={130} />
      <Tap x={195} y={OPTION_Y(2)} at={200} />
      <Tap x={240} y={NEXT_Y} at={270} />
    </Phone>
  );
};

const Result: React.FC<{len: number}> = () => {
  const f = useCurrentFrame();
  return (
    <Phone>
      <div style={{opacity: ramp(f, 0, 12)}}>
        <QuizResult glowAnswers={pulse(f, 70, 180)} />
      </div>
      <Tap x={285} y={58 + 8 + 128 + 12 + 28} at={210} />
    </Phone>
  );
};

const Stars: React.FC<{len: number}> = () => {
  const f = useCurrentFrame();
  const [nx, ny] = navXY(3);
  const rowY = 472;
  return (
    <Phone>
      <ParentHome />
      <Layer a={ramp(f, 116, 128)}>
        <ParentProfile rowGlow={pulse(f, 150, 230)} />
      </Layer>
      <Layer a={ramp(f, 236, 248)}>
        <ConsentScreen on={[f >= 300, false]} glow={pulse(f, 250, 360)} />
      </Layer>
      <Tap x={nx} y={ny} at={110} />
      <Tap x={195} y={rowY} at={228} />
      <Tap x={326} y={58 + 8 + 120 + 14 + 32} at={300} />
    </Phone>
  );
};

const Outro: React.FC<{len: number}> = ({len}) => (
  <OutroCard len={len} steps={["Open your child's profile", 'Tap Practice quizzes', 'Pick a quiz']}>
    <QuizHub />
  </OutroCard>
);

export const SCENES: SceneDef[] = [
  {id: 'intro', Screen: Intro},
  {id: 'open', caption: ['Step 1', "Open your child's profile"], Screen: Open},
  {id: 'home', caption: ['Step 2', 'Tap Practice quizzes'], Screen: Home},
  {id: 'list', caption: ['Step 3', 'Pick a quiz'], Screen: List},
  {id: 'take', caption: ['Step 4', 'Answer the questions'], Screen: Take},
  {id: 'result', caption: ['Step 5', 'See the score'], Screen: Result},
  {id: 'stars', caption: ['Good to know', 'Weekly quiz stars'], Screen: Stars},
  {id: 'outro', extra: 40, Screen: Outro},
];

export const parentQuiz = {id: 'parent-quiz', scenes: SCENES, durations, script, frames: totalFrames(SCENES, durations, script)};
