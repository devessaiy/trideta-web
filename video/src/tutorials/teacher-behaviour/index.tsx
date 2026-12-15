// Teacher: behaviour ratings and remarks (lib/screens/admin/affective_domain_screen.dart).
import React from 'react';
import {useCurrentFrame} from 'remotion';
import durations from './durations.json';
import script from './script.json';
import {TD} from '../../theme';
import {Avatar, Button, Chip, Field, H, Header, Icon, Label, Snack, T, Tag, Tap, TextBox, U, ramp} from '../../ui';
import {DropMenu, HOME_Y, HomeScreen, LockSheet, PHONE_H, PUPILS, STATUS_H} from '../../screens';
import {Intro as IntroCard, Outro as OutroCard, Phone, SceneDef, Zoom, fade, totalFrames} from '../../kit';

const TRAITS = ['Punctuality', 'Neatness', 'Honesty', 'Peer relationship', 'Manual dexterity'];
const LOCK_MSG = 'Authenticate to enter affective domains and remarks.';
const REMARK = 'Aisha is hardworking and kind to others.';
const NAMES = PUPILS.map((p) => {
  const [first, last] = p.name.split(' ');
  return `${last} ${first}`;
});

// Layout (logical px below the status bar).
const FIELD_Y = 104 + 29;
const LIST_TOP = 205; // first pupil card (absolute)
const IN_LIST = 147; // same, inside the scrolling list
const TILE_H = 72;
const rateX = (v: number) => 390 - 20 - 16 - (5 - v) * 39 - 17;
const rateY = (row: number) => LIST_TOP + TILE_H + row * 42 + 17;
const SAVE_Y = PHONE_H - STATUS_H - 12 - 28;

type Card = {ratings?: number[]; remark?: string; caret?: boolean; open?: number; focus?: boolean};

const RatingRow: React.FC<{title: string; value: number}> = ({title, value}) => (
  <div style={{display: 'flex', alignItems: 'center', marginBottom: 8}}>
    <T size={14} weight={500} style={{flex: 1}}>
      {title}
    </T>
    {[1, 2, 3, 4, 5].map((v) => (
      <div
        key={v}
        style={{
          width: 34,
          height: 34,
          marginLeft: 5,
          borderRadius: 17,
          background: v === value ? TD.ink : TD.bg,
          display: 'flex',
          alignItems: 'center',
          justifyContent: 'center',
        }}
      >
        <T size={13} weight={700} color={v === value ? TD.onInk : TD.ink}>
          {v}
        </T>
      </div>
    ))}
  </div>
);

const PupilTile: React.FC<{i: number; card?: Card}> = ({i, card = {}}) => {
  const open = card.open ?? 0;
  const ratings = card.ratings ?? [3, 3, 3, 3, 3];
  const hasRemark = !!card.remark && !card.focus;
  return (
    <div style={{background: TD.card, borderRadius: 24, marginBottom: 10, overflow: 'hidden'}}>
      <div style={{display: 'flex', alignItems: 'center', gap: 14, padding: '0 16px', height: TILE_H}}>
        <Avatar name={NAMES[i]} size={40} i={i} />
        <div style={{flex: 1}}>
          <T size={15}>{NAMES[i]}</T>
          <T size={12.5} weight={400} color={hasRemark ? TD.success : TD.muted}>
            {hasRemark ? 'Remark added' : 'Tap to rate and add remarks'}
          </T>
        </div>
        <Icon name="keyboard_arrow_down" size={24} color={open > 0.5 ? TD.ink : TD.muted} style={{transform: `rotate(${open * 180}deg)`}} />
      </div>
      {open > 0 && (
        <div style={{maxHeight: open * 420, overflow: 'hidden'}}>
          <div style={{padding: '0 16px 16px'}}>
            {TRAITS.map((t, k) => (
              <RatingRow key={t} title={t} value={ratings[k]} />
            ))}
            <div style={{height: 10}} />
            <TextBox label="Form teacher's remark" value={card.remark} focused={card.focus} caret={card.caret} lines={2} bg={TD.bg} />
            <div style={{height: 10}} />
            <TextBox label="Headmaster's remark" lines={2} trailing="lock" bg={TD.bg} />
          </div>
        </div>
      )}
    </div>
  );
};

const BehaviourScreen: React.FC<{
  classValue?: string;
  focusField?: boolean;
  cards?: Card[];
  cardsIn?: (i: number) => number;
  scroll?: number;
  pressed?: number;
  children?: React.ReactNode;
}> = ({classValue, focusField, cards, cardsIn, scroll = 0, pressed, children}) => (
  <div style={{position: 'absolute', inset: 0, display: 'flex', flexDirection: 'column'}}>
    <Header title="Behaviour and remarks" />
    <div style={{flex: 1, overflow: 'hidden', position: 'relative'}}>
      <div style={{padding: '8px 20px 0', transform: `translateY(${-scroll}px)`}}>
        <div style={{display: 'flex', gap: 8}}>
          <Tag text="2026/2027" tone="info" icon="event" />
          <Tag text="1st Term" tone="info" icon="schedule" />
        </div>
        <div style={{height: 12}} />
        <Field label="Class" value={classValue} icon="class" focused={focusField} />
        {cards ? (
          <>
            <Label text="25 students" />
            {cards.map((c, i) => {
              const a = cardsIn ? cardsIn(i) : 1;
              return (
                <div key={i} style={{opacity: a, transform: `translateY(${(1 - a) * 40}px)`}}>
                  <PupilTile i={i} card={c} />
                </div>
              );
            })}
          </>
        ) : (
          <div style={{display: 'flex', flexDirection: 'column', alignItems: 'center', textAlign: 'center', padding: '70px 24px 0'}}>
            <Chip icon="psychology" size={64} bg={TD.card} />
            <H size={19} style={{marginTop: 16}}>
              Pick a class
            </H>
            <U size={14.5} style={{marginTop: 6}}>
              {"Rate each student's behaviour and add remarks for the report card."}
            </U>
          </div>
        )}
      </div>
      {children}
    </div>
    {cards && (
      <div style={{padding: '8px 20px 12px', background: TD.bg}}>
        <Button label="Save" icon="save" pressed={pressed} />
      </div>
    )}
  </div>
);

const closed = (n = 5): Card[] => Array.from({length: n}, () => ({}));
const FINAL = [4, 5, 4, 3, 4];

// ---------------- scenes ----------------

const Intro: React.FC<{len: number}> = ({len}) => (
  <IntroCard len={len} kicker="TRIDETA · FOR TEACHERS" title="Behaviour and remarks">
    <HomeScreen target="behaviour" />
  </IntroCard>
);

const Home: React.FC<{len: number}> = ({len}) => {
  const f = useCurrentFrame();
  const tapAt = 104;
  const hl = ramp(f, 50, 66) * (1 - ramp(f, tapAt + 6, tapAt + 16));
  const sheet = ramp(f, 118, 130) * (1 - ramp(f, len - 12, len - 2));
  const done = ramp(f, 168, 172);
  const pulse = f < 168 ? (Math.sin(f / 5) + 1) / 2 : 0;
  return (
    <Phone>
      <div style={{opacity: fade(f, len + 8)}}>
        <HomeScreen target="behaviour" highlight={hl} />
        <LockSheet appear={sheet} done={done} pulse={pulse} message={LOCK_MSG} />
      </div>
      <Tap x={200} y={HOME_Y.behaviour} at={tapAt} show={[76, tapAt + 14]} />
      <Tap x={195} y={624} at={160} show={[140, 180]} />
    </Phone>
  );
};

const CLASSES = ['BASIC 1', 'BASIC 2', 'BASIC 3', 'BASIC 4'];

const Pick: React.FC<{len: number}> = () => {
  const f = useCurrentFrame();
  const open = f >= 90 && f < 134;
  const chosen = f >= 134;
  return (
    <Phone>
      <div style={{opacity: ramp(f, 0, 8)}}>
        <BehaviourScreen
          classValue={chosen ? 'BASIC 2' : undefined}
          focusField={open}
          cards={chosen ? closed() : undefined}
          cardsIn={(i) => ramp(f, 140 + i * 8, 156 + i * 8)}
        >
          {open && <DropMenu top={FIELD_Y - 58 + 35} items={CLASSES} selected={f >= 120 ? 1 : -1} appear={ramp(f, 90, 98)} />}
        </BehaviourScreen>
      </div>
      <Tap x={195} y={FIELD_Y} at={86} />
      <Tap x={120} y={FIELD_Y + 35 + 8 + 48 + 24} at={128} />
    </Phone>
  );
};

const Open: React.FC<{len: number}> = () => {
  const f = useCurrentFrame();
  const open = ramp(f, 46, 64);
  const cards = closed();
  cards[0] = {open};
  return (
    <Phone>
      <BehaviourScreen classValue="BASIC 2" cards={cards} />
      <Tap x={160} y={LIST_TOP + TILE_H / 2} at={40} />
    </Phone>
  );
};

// Each rating tap: [frame, trait row, value]
const RATE_TAPS: [number, number, number][] = [
  [60, 0, 4],
  [110, 1, 5],
  [160, 2, 4],
  [218, 4, 4],
];
const RateScene: React.FC<{len: number}> = ({len}) => {
  const f = useCurrentFrame();
  const z = 1 + 0.45 * ramp(f, 0, 26) * (1 - ramp(f, len - 34, len - 8));
  const ratings = [3, 3, 3, 3, 3];
  for (const [at, row, v] of RATE_TAPS) if (f >= at) ratings[row] = v;
  const cards = closed();
  cards[0] = {open: 1, ratings};
  return (
    <Zoom z={z} originY={1100}>
      <Phone>
        <BehaviourScreen classValue="BASIC 2" cards={cards} />
        {RATE_TAPS.map(([at, row, v]) => (
          <Tap key={at} x={rateX(v)} y={rateY(row)} at={at} />
        ))}
      </Phone>
    </Zoom>
  );
};

const RemarkScene: React.FC<{len: number}> = () => {
  const f = useCurrentFrame();
  const scroll = 150 * ramp(f, 10, 34);
  const typed = Math.max(0, Math.min(REMARK.length, Math.floor((f - 60) / 2.6)));
  const cards = closed();
  cards[0] = {open: 1, ratings: FINAL, remark: REMARK.slice(0, typed), focus: f >= 50, caret: Math.floor(f / 15) % 2 === 0};
  // Point at the locked Headmaster's remark while the voice mentions it.
  const lockGlow = ramp(f, 186, 196);
  return (
    <Phone>
      <BehaviourScreen classValue="BASIC 2" cards={cards} scroll={scroll}>
        {lockGlow > 0 && (
          <div
            style={{
              position: 'absolute',
              left: 34,
              right: 34,
              top: IN_LIST + TILE_H + 5 * 42 + 10 + 80 + 10 - scroll,
              height: 80,
              borderRadius: 26,
              boxShadow: `0 0 0 ${2 + lockGlow * 3}px rgba(154,91,0,${0.55 * lockGlow})`,
            }}
          />
        )}
      </BehaviourScreen>
      <Tap x={195} y={LIST_TOP + TILE_H + 5 * 42 + 10 + 40 - 150} at={46} />
    </Phone>
  );
};

const SaveScene: React.FC<{len: number}> = () => {
  const f = useCurrentFrame();
  const open = 1 - ramp(f, 30, 48);
  const scroll = 150 * (1 - ramp(f, 26, 48));
  const cards = closed();
  cards[0] = {open, ratings: FINAL, remark: REMARK};
  cards[1] = {remark: 'x'};
  const saveAt = 96;
  return (
    <Phone>
      <BehaviourScreen classValue="BASIC 2" cards={cards} scroll={scroll} pressed={f >= saveAt && f < saveAt + 6 ? 1 : 0} />
      <Snack text="Traits & Remarks Saved!" appear={ramp(f, saveAt + 10, saveAt + 20)} bottom={90} />
      <Tap x={160} y={LIST_TOP + TILE_H / 2 - 150} at={24} show={[10, 36]} />
      <Tap x={195} y={SAVE_Y} at={saveAt} />
    </Phone>
  );
};

const Outro: React.FC<{len: number}> = ({len}) => (
  <OutroCard len={len} steps={['Choose the class', 'Rate and add a remark', 'Tap Save']}>
    <BehaviourScreen classValue="BASIC 2" cards={closed()} />
  </OutroCard>
);

export const SCENES: SceneDef[] = [
  {id: 'intro', Screen: Intro},
  {id: 'home', caption: ['Step 1', 'Open Behaviour and remarks'], Screen: Home},
  {id: 'pick', caption: ['Step 2', 'Choose your class'], Screen: Pick},
  {id: 'open', caption: ['Step 3', 'Open a pupil'], Screen: Open},
  {id: 'rate', caption: ['Step 4', 'Rate from 1 to 5'], solid: true, Screen: RateScene},
  {id: 'remark', caption: ['Step 5', 'Write your remark'], Screen: RemarkScene},
  {id: 'save', caption: ['Step 6', 'Tap Save'], Screen: SaveScene},
  {id: 'outro', extra: 40, Screen: Outro},
];

export const teacherBehaviour = {
  id: 'teacher-behaviour',
  scenes: SCENES,
  durations,
  script,
  frames: totalFrames(SCENES, durations, script),
};
