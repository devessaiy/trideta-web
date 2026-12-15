// The Trideta screens used in the teacher "Enter scores" guide, rebuilt from
// lib/screens/teacher/teacher_dashboard_screen.dart and
// lib/screens/admin/result_computation_screen.dart (light mode). Sizes are
// Flutter logical pixels; the phone frame scales everything up.
import React from 'react';
import {TD, gradeOf, gradeTone, toneBg, toneFg} from './theme';
import {Button, Card, Chip, Field, H, Header, Icon, Label, POPPINS, T, Tag, U} from './ui';

export const PHONE_W = 390;
export const PHONE_H = 800;
export const STATUS_H = 30;

export const StatusBar: React.FC<{offline?: boolean}> = ({offline}) => (
  <div style={{height: STATUS_H, display: 'flex', alignItems: 'center', padding: '0 26px', justifyContent: 'space-between'}}>
    <T size={14} weight={500}>
      9:41
    </T>
    <div style={{display: 'flex', gap: 5, alignItems: 'center'}}>
      <Icon name="signal" size={16} />
      <Icon name={offline ? 'wifi_off' : 'wifi'} size={16} color={offline ? TD.danger : TD.ink} />
      <Icon name="battery" size={16} style={{transform: 'rotate(90deg)'}} />
    </div>
  </div>
);

// ---------------- Teacher home ----------------

export type HomeTarget = 'attendance' | 'scores' | 'behaviour' | 'notes';
/** Centre (logical y, below the status bar) of each home card, for Tap markers. */
export const HOME_Y: Record<HomeTarget, number> = {attendance: 280, scores: 410, behaviour: 492, notes: 576};

const Glow: React.FC<{on: number; children: React.ReactNode}> = ({on, children}) => (
  <div style={{borderRadius: TD.rCard, boxShadow: on > 0 ? `0 0 0 ${3 + on * 3}px rgba(79,91,213,${0.55 * on})` : 'none', marginBottom: 8}}>{children}</div>
);

export const HomeScreen: React.FC<{highlight?: number; target?: HomeTarget}> = ({highlight = 0, target = 'scores'}) => (
  <div style={{padding: '12px 20px 0'}}>
    <div style={{display: 'flex', alignItems: 'center', gap: 14}}>
      <div
        style={{
          width: 52,
          height: 52,
          borderRadius: 26,
          background: TD.blue,
          display: 'flex',
          alignItems: 'center',
          justifyContent: 'center',
        }}
      >
        <H size={20} color={TD.info}>
          S
        </H>
      </div>
      <div style={{flex: 1}}>
        <U size={13}>Sunrise Model School</U>
        <H size={26}>Hello, Amina</H>
      </div>
      <div style={{width: 44, height: 44, borderRadius: 22, background: TD.card, display: 'flex', alignItems: 'center', justifyContent: 'center'}}>
        <Icon name="notifications_none" size={22} />
      </div>
    </div>
    <div style={{height: 18}} />
    <div style={{background: TD.mint, borderRadius: TD.rCard, padding: '20px 20px', display: 'flex', alignItems: 'center'}}>
      <div style={{flex: 1}}>
        <U size={13}>This term</U>
        <H size={30} style={{marginTop: 4}}>
          2026/2027
        </H>
        <U size={14} style={{marginTop: 2}}>
          1st Term
        </U>
      </div>
      <Chip icon="calendar_month" />
    </div>
    <Label text="Classroom" />
    <Glow on={target === 'attendance' ? highlight : 0}>
      <Card color={TD.yellow} icon="people_alt" title="My students and attendance" subtitle="Class list and daily attendance" style={{marginBottom: 0}} />
    </Glow>
    <Label text="Results and lessons" />
    <Glow on={target === 'scores' ? highlight : 0}>
      <Card color={TD.blue} icon="edit_document" title="Enter scores" subtitle="CA and exam marks" style={{marginBottom: 0}} />
    </Glow>
    <Glow on={target === 'behaviour' ? highlight : 0}>
      <Card color={TD.purple} icon="psychology" title="Behaviour and remarks" subtitle="Rate behaviour and add class teacher comments" style={{marginBottom: 0}} />
    </Glow>
    <Glow on={target === 'notes' ? highlight : 0}>
      <Card color={TD.mint} icon="menu_book" title="Lesson notes" subtitle="Syllabus downloads and your lesson notes" style={{marginBottom: 0}} />
    </Glow>
  </div>
);

// Android biometric prompt (local_auth) over the dimmed home screen.
export const LockSheet: React.FC<{appear: number; done: number; pulse: number; message?: string}> = ({
  appear,
  done,
  pulse,
  message = 'Authenticate to modify student examination scores.',
}) => (
  <div style={{position: 'absolute', inset: 0, background: `rgba(0,0,0,${0.4 * appear})`}}>
    <div
      style={{
        position: 'absolute',
        left: 0,
        right: 0,
        bottom: 0,
        background: TD.bg,
        borderRadius: '28px 28px 0 0',
        padding: '28px 24px 34px',
        transform: `translateY(${(1 - appear) * 100}%)`,
        display: 'flex',
        flexDirection: 'column',
        alignItems: 'center',
        textAlign: 'center',
      }}
    >
      <H size={20}>Authentication required</H>
      <U size={14.5} style={{marginTop: 8}}>
        {message}
      </U>
      <div
        style={{
          marginTop: 26,
          width: 76,
          height: 76,
          borderRadius: 38,
          background: done > 0.5 ? TD.mint : TD.blue,
          display: 'flex',
          alignItems: 'center',
          justifyContent: 'center',
          transform: `scale(${1 + pulse * 0.08})`,
        }}
      >
        <Icon name={done > 0.5 ? 'check' : 'fingerprint'} size={44} color={done > 0.5 ? TD.success : TD.info} />
      </div>
      <U size={13.5} style={{marginTop: 12}}>
        {done > 0.5 ? 'Confirmed' : 'Touch the fingerprint sensor'}
      </U>
      <T size={15} weight={500} color={TD.info} style={{marginTop: 22}}>
        Use PIN
      </T>
    </div>
  </div>
);

// ---------------- Enter scores ----------------

export type Pupil = {name: string; adm: string; v: [string, string, string, string]};

export const PARTS = [
  {label: 'Attendance', max: 5},
  {label: 'Assignment', max: 10},
  {label: 'Mid-Term', max: 25},
  {label: 'Exam', max: 60},
];

export const PUPILS: Pupil[] = [
  {name: 'Aisha Bello', adm: 'SMS/24/001', v: ['', '', '', '']},
  {name: 'Chidera Okafor', adm: 'SMS/24/002', v: ['', '', '', '']},
  {name: 'Daniel Adeyemi', adm: 'SMS/24/003', v: ['', '', '', '']},
  {name: 'Fatima Yusuf', adm: 'SMS/24/004', v: ['', '', '', '']},
  {name: 'Ibrahim Musa', adm: 'SMS/24/005', v: ['', '', '', '']},
];

const num = (s: string) => (s === '' ? 0 : Number(s));
export const totalOf = (v: string[]) => v.reduce((a, s) => a + num(s), 0);

const ScoreBox: React.FC<{label: string; value: string; focused?: boolean; disabled?: boolean; flex: number; caret?: boolean}> = ({
  label,
  value,
  focused,
  disabled,
  flex,
  caret,
}) => (
  <div style={{flex, minWidth: 0}}>
    <U size={11.5} style={{whiteSpace: 'nowrap', overflow: 'hidden', textOverflow: 'ellipsis'}}>
      {label}
    </U>
    <div
      style={{
        marginTop: 4,
        height: 44,
        borderRadius: 14,
        background: TD.bg,
        boxShadow: focused ? `inset 0 0 0 1.4px ${TD.ink}` : 'none',
        display: 'flex',
        alignItems: 'center',
        justifyContent: 'center',
        fontFamily: 'inherit',
      }}
    >
      <T size={15} weight={600} color={disabled ? TD.faint : TD.ink}>
        {value}
        {caret && <span style={{display: 'inline-block', width: 1.5, height: 18, background: TD.ink, marginLeft: 1, verticalAlign: 'middle'}} />}
      </T>
    </div>
  </div>
);

export const PupilCard: React.FC<{
  i: number;
  p: Pupil;
  focus?: number;
  caret?: boolean;
  locked?: boolean;
  badgePulse?: number;
  style?: React.CSSProperties;
}> = ({i, p, focus = -1, caret, locked, badgePulse = 0, style}) => {
  const total = totalOf(p.v);
  const g = gradeOf(total);
  const tone = gradeTone(g);
  return (
    <Card padding="14px 16px 16px" style={style}>
      <div style={{display: 'flex', alignItems: 'center', gap: 12}}>
        <Chip size={38}>
          <H size={14}>{i + 1}</H>
        </Chip>
        <div style={{flex: 1, minWidth: 0}}>
          <T size={15} style={{whiteSpace: 'nowrap', overflow: 'hidden', textOverflow: 'ellipsis'}}>
            {p.name}
          </T>
          <U size={12.5}>{p.adm}</U>
        </div>
        <div
          style={{
            padding: '6px 10px',
            borderRadius: 12,
            background: toneBg(tone) === TD.card ? TD.chip : toneBg(tone),
            display: 'flex',
            alignItems: 'baseline',
            transform: `scale(${1 + badgePulse * 0.12})`,
          }}
        >
          <H size={15}>{total.toFixed(1)}</H>
          <span style={{fontFamily: POPPINS, fontWeight: 700, fontSize: 15, color: toneFg(tone), marginLeft: 8}}>{g}</span>
        </div>
      </div>
      <div style={{display: 'flex', gap: 8, marginTop: 14}}>
        {PARTS.map((part, k) => (
          <ScoreBox
            key={k}
            label={`${part.label} (${part.max})`}
            value={p.v[k]}
            focused={focus === k}
            caret={caret && focus === k}
            disabled={locked}
            flex={k === 3 ? 2 : 1}
          />
        ))}
      </div>
    </Card>
  );
};

export const DropMenu: React.FC<{top: number; items: string[]; selected: number; appear: number}> = ({top, items, selected, appear}) => (
  <div
    style={{
      position: 'absolute',
      left: 20,
      right: 20,
      top,
      background: TD.bg,
      borderRadius: 18,
      boxShadow: '0 10px 30px rgba(0,0,0,0.18)',
      padding: '8px 0',
      opacity: appear,
      transform: `translateY(${(1 - appear) * -8}px)`,
    }}
  >
    {items.map((it, k) => (
      <div key={k} style={{padding: '13px 20px', background: k === selected ? TD.card : 'transparent'}}>
        <T size={16} weight={400}>
          {it}
        </T>
      </div>
    ))}
  </div>
);

export const ScoresScreen: React.FC<{
  classValue?: string;
  subjectValue?: string;
  focusField?: 'class' | 'subject';
  pupils?: Pupil[];
  cardsIn?: (i: number) => number;
  focus?: {card: number; box: number; caret: boolean};
  locked?: boolean;
  saveLoading?: number;
  savePressed?: number;
  badgePulse?: number;
  children?: React.ReactNode;
}> = ({classValue, subjectValue, focusField, pupils, cardsIn, focus, locked, saveLoading, savePressed, badgePulse, children}) => {
  const show = !!(classValue && subjectValue && pupils);
  return (
    <div style={{position: 'absolute', inset: 0, display: 'flex', flexDirection: 'column'}}>
      <Header title="Enter scores" />
      <div style={{flex: 1, overflow: 'hidden', padding: '8px 20px 0', position: 'relative'}}>
        <div style={{display: 'flex', gap: 8}}>
          <Tag text="2026/2027" tone="info" icon="event" />
          <Tag text="1st Term" tone="info" icon="schedule" />
        </div>
        <div style={{display: 'flex', flexDirection: 'column', gap: 12, marginTop: 12}}>
          <Field label="Class" value={classValue} icon="class" focused={focusField === 'class'} />
          <Field label="Subject" value={subjectValue} icon="menu_book" focused={focusField === 'subject'} />
        </div>
        <div style={{height: 4}} />
        {!show ? (
          <div style={{display: 'flex', flexDirection: 'column', alignItems: 'center', textAlign: 'center', padding: '60px 24px 0'}}>
            <Chip icon="edit_note" size={64} bg={TD.card} />
            <H size={19} style={{marginTop: 16}}>
              Pick a class and subject
            </H>
            <U size={14.5} style={{marginTop: 6}}>
              The students appear here so you can enter their scores.
            </U>
          </div>
        ) : (
          <>
            {locked && (
              <div style={{marginTop: 14, background: TD.yellow, borderRadius: 22, padding: '14px 16px 14px 14px', display: 'flex', gap: 12}}>
                <Chip icon="lock" size={36} color={TD.warning} />
                <div style={{flex: 1}}>
                  <T size={15} weight={600} color={TD.warning}>
                    Published and locked
                  </T>
                  <T size={13.5} weight={400} style={{marginTop: 3, lineHeight: 1.4}}>
                    Results for this term are published, so scores are locked.
                  </T>
                </div>
              </div>
            )}
            <Label text={`${subjectValue} · 25 students`} />
            {pupils!.map((p, i) => {
              const a = cardsIn ? cardsIn(i) : 1;
              return (
                <PupilCard
                  key={i}
                  i={i}
                  p={p}
                  locked={locked}
                  focus={focus && focus.card === i ? focus.box : -1}
                  caret={focus?.caret}
                  badgePulse={i === 0 ? badgePulse : 0}
                  style={{opacity: a, transform: `translateY(${(1 - a) * 40}px)`}}
                />
              );
            })}
          </>
        )}
        {children}
      </div>
      {show && (
        <div style={{padding: '8px 20px 14px', background: TD.bg}}>
          <Button
            label={locked ? 'Published and locked' : 'Save scores'}
            icon={locked ? 'lock' : 'save'}
            disabled={locked}
            loading={saveLoading}
            pressed={savePressed}
          />
        </div>
      )}
    </div>
  );
};
