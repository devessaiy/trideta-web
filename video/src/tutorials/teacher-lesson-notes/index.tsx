// Teacher: lesson notes and quiz questions (lib/screens/teacher/teacher_documents_screen.dart,
// lib/widgets/docs_widgets.dart, lib/screens/shared/quiz_questions_screen.dart).
import React from 'react';
import {useCurrentFrame} from 'remotion';
import durations from './durations.json';
import script from './script.json';
import {TD, Tone} from '../../theme';
import {Button, Chip, Field, Group, H, Header, Icon, Label, Notice, Pill, Row, Segmented, Sheet, Snack, T, Tag, Tap, TextBox, U, ramp} from '../../ui';
import {DropMenu, HOME_Y, HomeScreen, PHONE_H, STATUS_H} from '../../screens';
import {Callout, Intro as IntroCard, Outro as OutroCard, Phone, SceneDef, fade, totalFrames} from '../../kit';

type Status = 'draft' | 'submitted' | 'approved' | 'returned';
type Note = {week: number; topic: string; status: Status; comment?: string; bg: string};
const STATUS_TAG: Record<Status, [string, Tone]> = {
  draft: ['Draft', 'neutral'],
  submitted: ['Waiting for review', 'warning'],
  approved: ['Approved', 'success'],
  returned: ['Returned', 'danger'],
};
const COMMENT = 'Please add the class exercise for this week.';
const OLD: Note[] = [
  {week: 3, topic: 'Telling the time', status: 'draft', bg: TD.yellow},
  {week: 2, topic: 'Shapes and sizes', status: 'approved', bg: TD.mint},
];
const newNote = (status: Status): Note => ({week: 4, topic: 'Fractions', status, comment: status === 'returned' ? COMMENT : undefined, bg: TD.blue});

// Layout (logical px below the status bar).
const SEG_Y = 66 + 27;
const LIST_TOP = 134;
const CARD_H = 110;
const BOTTOM_Y = PHONE_H - STATUS_H - 16 - 28;

const Glow: React.FC<{on: number; r?: number; children: React.ReactNode}> = ({on, r = TD.rCard, children}) => (
  <div style={{borderRadius: r, boxShadow: on > 0 ? `0 0 0 ${2 + on * 3}px rgba(79,91,213,${0.5 * on})` : 'none'}}>{children}</div>
);

const NoteCard: React.FC<{n: Note; glow?: number}> = ({n, glow = 0}) => {
  const [label, tone] = STATUS_TAG[n.status];
  return (
    <div style={{marginBottom: 8}}>
      <Glow on={glow}>
        <div style={{background: TD.card, borderRadius: TD.rCard, padding: '14px 16px', display: 'flex', gap: 12, alignItems: 'flex-start'}}>
          <Chip icon="menu_book" bg={n.bg} />
          <div style={{flex: 1}}>
            <T size={15}>{`Week ${n.week}: ${n.topic}`}</T>
            <U size={12.5} style={{marginTop: 3}}>
              BASIC 2 · MATHEMATICS · 1st Term
            </U>
            <div style={{marginTop: 8}}>
              <Tag text={label} tone={tone} />
            </div>
            {n.comment && (
              <T size={12.5} weight={700} color={TD.danger} style={{marginTop: 8}}>
                {`Admin: ${n.comment}`}
              </T>
            )}
          </div>
          <Icon name="chevron_right" size={22} color={TD.muted} />
        </div>
      </Glow>
    </div>
  );
};

const DOCS = [
  {title: 'Mathematics scheme of work', kind: 'Scheme of work', date: '2 Sep 2026'},
  {title: 'Mathematics syllabus', kind: 'Syllabus', date: '2 Sep 2026'},
];

const NotesPage: React.FC<{tab: number; notes?: Note[]; glows?: number[]; segGlow?: number; pressed?: number; children?: React.ReactNode}> = ({
  tab,
  notes = OLD,
  glows = [],
  segGlow = 0,
  pressed = 0,
  children,
}) => (
  <div style={{position: 'absolute', inset: 0, display: 'flex', flexDirection: 'column'}}>
    <Header title="Lesson notes" trailing="insights" />
    <div style={{flex: 1, overflow: 'hidden', padding: '8px 20px 0'}}>
      <Glow on={segGlow} r={27}>
        <Segmented labels={[`My notes · ${notes.length}`, 'From admin · 2']} index={tab} />
      </Glow>
      <div style={{height: 14}} />
      {tab === 0 ? (
        notes.map((n, i) => <NoteCard key={`${n.week}`} n={n} glow={glows[i] ?? 0} />)
      ) : (
        <Group>
          {DOCS.map((d) => (
            <div key={d.title} style={{display: 'flex', alignItems: 'center', gap: 14, padding: '14px 16px'}}>
              <Chip icon="picture_as_pdf" size={44} bg={TD.red} />
              <div style={{flex: 1}}>
                <T size={15}>{d.title}</T>
                <U size={12.5}>BASIC 2 · MATHEMATICS</U>
                <U size={12.5}>{`${d.kind} · 2026/2027 · 1st Term · ${d.date}`}</U>
              </div>
              <Icon name="download" size={22} />
            </div>
          ))}
        </Group>
      )}
    </div>
    {tab === 0 && (
      <div style={{padding: '8px 20px 16px'}}>
        <Button label="New lesson note" icon="note_add" pressed={pressed} />
      </div>
    )}
    {children}
  </div>
);

// ---------------- New lesson note sheet ----------------

const SHEET = {cls: 377, week: 449, topic: 521, pdf: 611, buttons: 716};

const PdfTile: React.FC<{picked: boolean}> = ({picked}) => (
  <div style={{background: picked ? TD.mint : TD.card, borderRadius: 22, padding: '12px 14px', display: 'flex', gap: 12, alignItems: 'center'}}>
    <Chip icon={picked ? 'picture_as_pdf' : 'attach_file'} size={42} />
    <div style={{flex: 1}}>
      <T size={15}>{picked ? 'week-4-fractions.pdf' : 'Choose a PDF file'}</T>
      <U size={12.5}>{picked ? '412 KB · tap to change' : 'Tap to pick from your device'}</U>
    </div>
  </div>
);

const NewNoteSheet: React.FC<{
  appear: number;
  cls?: string;
  week: string;
  topic: string;
  topicFocus?: boolean;
  caret?: boolean;
  picked: boolean;
  hintGlow?: number;
  draftGlow?: number;
  submit?: number;
  loading?: number;
}> = ({appear, cls, week, topic, topicFocus, caret, picked, hintGlow = 0, draftGlow = 0, submit = 0, loading}) => (
  <Sheet appear={appear}>
    <H size={22}>New lesson note</H>
    <U size={13.5} style={{marginTop: 2}}>
      1st Term, 2026/2027
    </U>
    <div style={{height: 18}} />
    <Field label="Class and subject" value={cls} icon="class" />
    <div style={{height: 14}} />
    <Field label="Week" value={week} icon="event" />
    <div style={{height: 14}} />
    <TextBox label="Topic" value={topic} focused={topicFocus} caret={caret} />
    <div style={{textAlign: 'right', padding: '4px 12px 0'}}>
      <U size={11.5}>{`${topic.length}/200`}</U>
    </div>
    <div style={{height: 6}} />
    <PdfTile picked={picked} />
    <div style={{height: 6}} />
    <div style={{display: 'inline-block', borderRadius: 8, padding: '2px 4px', background: hintGlow > 0 ? `rgba(255,214,102,${0.6 * hintGlow})` : 'transparent'}}>
      <U size={12}>Use a typed PDF of 2 MB or less.</U>
    </div>
    <div style={{display: 'flex', gap: 10, marginTop: 20}}>
      <div style={{flex: 1}}>
        <Glow on={draftGlow} r={999}>
          <div style={{height: 56, borderRadius: 999, background: TD.card, display: 'flex', alignItems: 'center', justifyContent: 'center'}}>
            <T size={16} weight={600}>
              Save draft
            </T>
          </div>
        </Glow>
      </div>
      <div style={{flex: 1}}>
        <Button label="Submit" icon="send" pressed={submit} loading={loading} />
      </div>
    </div>
  </Sheet>
);

// ---------------- One note: detail sheet ----------------

const NoteSheet: React.FC<{appear: number; n: Note; pressed?: number; rowGlow?: number}> = ({appear, n, pressed = 0, rowGlow = 0}) => {
  const [label, tone] = STATUS_TAG[n.status];
  const editable = n.status === 'draft' || n.status === 'returned';
  return (
    <Sheet appear={appear}>
      <div style={{display: 'flex', alignItems: 'flex-start', gap: 10}}>
        <div style={{flex: 1}}>
          <H size={20}>{`Week ${n.week}: ${n.topic}`}</H>
          <U size={13} style={{marginTop: 4}}>
            BASIC 2 · MATHEMATICS · 1st Term
          </U>
        </div>
        <Tag text={label} tone={tone} />
      </div>
      <div style={{height: 16}} />
      {n.status === 'returned' && <Notice tone="danger" icon="comment" title="Admin feedback" text={COMMENT} />}
      {n.status === 'approved' && <Notice tone="success" icon="verified" text="This note is approved and locked. Quiz questions come from it." />}
      <div style={{height: 2}} />
      <Group bg={TD.card}>
        <Row icon="picture_as_pdf" title="Open PDF" />
        {editable && <Row icon="swap_horiz" title="Replace the PDF" />}
        {n.status === 'approved' && (
          <Glow on={rowGlow} r={0}>
            <Row icon="quiz" title="Quiz questions" />
          </Glow>
        )}
        {editable && <Row icon="delete_outline" chipBg={TD.red} chipColor={TD.danger} title="Delete this note" titleColor={TD.danger} />}
      </Group>
      {editable && (
        <div style={{marginTop: 16}}>
          <Button label={n.status === 'returned' ? 'Submit again' : 'Submit for approval'} icon="send" pressed={pressed} />
        </div>
      )}
    </Sheet>
  );
};

// ---------------- Quiz questions page ----------------

type Q = {q: string; options: string[]; correct: number; status: 'pending' | 'active' | 'removed'};
const QUESTIONS: Q[] = [
  {q: 'What is 1/2 + 1/4?', options: ['3/4', '2/6', '1/6', '2/4'], correct: 0, status: 'pending'},
  {q: 'Which fraction is the biggest?', options: ['1/8', '1/3', '1/2', '1/5'], correct: 2, status: 'pending'},
  {q: 'A pizza is cut into 4 equal parts. Tola eats 1 part. What fraction is left?', options: ['1/4', '3/4', '4/3', '2/4'], correct: 1, status: 'active'},
];
const QTAG: Record<Q['status'], [string, Tone]> = {active: ['Approved', 'success'], removed: ['Removed', 'danger'], pending: ['Waiting for review', 'warning']};

const QuestionCard: React.FC<{i: number; q: Q; approvePressed?: number; removePressed?: number}> = ({i, q, approvePressed = 0, removePressed = 0}) => {
  const [label, tone] = QTAG[q.status];
  return (
    <div style={{opacity: q.status === 'removed' ? 0.55 : 1, background: TD.card, borderRadius: TD.rCard, padding: '14px 16px', marginBottom: 8}}>
      <div style={{display: 'flex', alignItems: 'center'}}>
        <U size={12.5} style={{flex: 1}}>{`Question ${i + 1}`}</U>
        <Tag text={label} tone={tone} />
      </div>
      <T size={15.5} style={{marginTop: 8, lineHeight: 1.4}}>
        {q.q}
      </T>
      <div style={{height: 10}} />
      {q.options.map((o, k) => (
        <div key={k} style={{display: 'flex', gap: 8, alignItems: 'center', marginBottom: 6, padding: '8px 12px', borderRadius: 14, background: k === q.correct ? TD.mint : TD.bg}}>
          <T size={14} weight={800}>{`${'ABCD'[k]}.`}</T>
          <T size={14} weight={k === q.correct ? 700 : 500} style={{flex: 1}}>
            {o}
          </T>
          {k === q.correct && <Icon name="check_circle" size={18} color={TD.success} />}
        </div>
      ))}
      <div style={{display: 'flex', justifyContent: 'flex-end', gap: 8, marginTop: 6}}>
        {q.status === 'pending' && <Pill small text="Approve" icon="check" bg={TD.ink} color={TD.onInk} pressed={approvePressed} />}
        {q.status !== 'removed' ? <Pill small text="Remove" icon="delete_outline" bg={TD.red} color={TD.danger} pressed={removePressed} /> : <Pill small text="Restore" icon="undo" />}
      </div>
    </div>
  );
};

const QuizPage: React.FC<{qs: Q[]; scroll?: number; heroGlow?: number; pressA?: number; pressR?: number}> = ({qs, scroll = 0, heroGlow = 0, pressA = 0, pressR = 0}) => {
  const active = qs.filter((q) => q.status === 'active').length;
  const pending = qs.filter((q) => q.status === 'pending').length;
  return (
    <div style={{position: 'absolute', inset: 0, display: 'flex', flexDirection: 'column', background: TD.bg}}>
      <Header title="Quiz questions" />
      <div style={{flex: 1, overflow: 'hidden', padding: '8px 20px 0'}}>
        <div style={{transform: `translateY(${-scroll}px)`}}>
          <T size={15} style={{lineHeight: 1.35}}>
            BASIC 2 · MATHEMATICS · Week 4: Fractions
          </T>
          <div style={{height: 12}} />
          <Glow on={heroGlow}>
            <div style={{background: TD.purple, borderRadius: TD.rCard, padding: '18px 20px', display: 'flex', alignItems: 'center', gap: 12}}>
              <div style={{flex: 1}}>
                <U size={13}>Questions</U>
                <H size={24} style={{marginTop: 4}}>{`${active} of ${qs.length} approved`}</H>
                <U size={13} style={{marginTop: 4}}>
                  {pending > 0 ? `${pending} waiting for your review. Students see only approved questions.` : 'Students see only approved questions.'}
                </U>
              </div>
              <Chip icon="quiz" size={48} />
            </div>
          </Glow>
          {pending > 0 && (
            <div style={{marginTop: 12}}>
              <Button label={`Approve all waiting (${pending})`} icon="done_all" />
            </div>
          )}
          <Label text="Questions" />
          {qs.map((q, i) => (
            <QuestionCard key={i} i={i} q={q} approvePressed={i === 0 ? pressA : 0} removePressed={i === 1 ? pressR : 0} />
          ))}
        </div>
      </div>
    </div>
  );
};

// ---------------- scenes ----------------

const press = (f: number, at: number) => (f >= at && f < at + 6 ? 1 : 0);

const Intro: React.FC<{len: number}> = ({len}) => (
  <IntroCard len={len} kicker="TRIDETA · FOR TEACHERS" title="Lesson notes and quizzes">
    <HomeScreen target="notes" />
  </IntroCard>
);

const Home: React.FC<{len: number}> = ({len}) => {
  const f = useCurrentFrame();
  const tapAt = 92;
  const hl = ramp(f, 40, 56) * (1 - ramp(f, tapAt + 6, tapAt + 16));
  return (
    <Phone>
      <div style={{opacity: fade(f, len + 8)}}>
        <HomeScreen target="notes" highlight={hl} />
      </div>
      <Tap x={200} y={HOME_Y.notes} at={tapAt} show={[64, tapAt + 16]} />
    </Phone>
  );
};

const Tabs: React.FC<{len: number}> = () => {
  const f = useCurrentFrame();
  const tab = f >= 236 ? 0 : 1;
  const seg = ramp(f, 14, 26) * (1 - ramp(f, 60, 72));
  return (
    <Phone>
      <div style={{opacity: ramp(f, 0, 8)}}>
        <NotesPage tab={tab} segGlow={seg} />
      </div>
      <Tap x={110} y={SEG_Y} at={232} />
    </Phone>
  );
};

const NewScene: React.FC<{len: number}> = () => {
  const f = useCurrentFrame();
  const tapAt = 108;
  const sheet = ramp(f, tapAt + 8, tapAt + 22);
  return (
    <Phone>
      <NotesPage tab={0} pressed={press(f, tapAt)} />
      <NewNoteSheet appear={sheet} cls="BASIC 2 · MATHEMATICS" week="Week 1" topic="" picked={false} />
      <Tap x={195} y={BOTTOM_Y} at={tapAt} />
    </Phone>
  );
};

const TOPIC = 'Fractions';
const FormScene: React.FC<{len: number}> = () => {
  const f = useCurrentFrame();
  const clsOpen = f >= 22 && f < 52;
  const weekOpen = f >= 84 && f < 118;
  const week = f >= 118 ? 'Week 4' : 'Week 1';
  const typed = Math.max(0, Math.min(TOPIC.length, Math.floor((f - 150) / 4)));
  return (
    <Phone>
      <NotesPage tab={0} />
      <NewNoteSheet
        appear={1}
        cls="BASIC 2 · MATHEMATICS"
        week={week}
        topic={TOPIC.slice(0, typed)}
        topicFocus={f >= 140 && f < 226}
        caret={Math.floor(f / 15) % 2 === 0}
        picked={f >= 244}
        hintGlow={ramp(f, 290, 302)}
      />
      {clsOpen && <DropMenu top={SHEET.cls + 35} items={['BASIC 2 · MATHEMATICS', 'BASIC 3 · MATHEMATICS']} selected={f >= 40 ? 0 : -1} appear={ramp(f, 22, 30)} />}
      {weekOpen && <DropMenu top={SHEET.week - 230} items={['Week 1', 'Week 2', 'Week 3', 'Week 4', 'Week 5']} selected={f >= 106 ? 3 : -1} appear={ramp(f, 84, 92)} />}
      <Tap x={195} y={SHEET.cls} at={18} />
      <Tap x={140} y={SHEET.cls + 35 + 8 + 24} at={46} />
      <Tap x={195} y={SHEET.week} at={80} />
      <Tap x={110} y={SHEET.week - 230 + 8 + 3 * 47.6 + 24} at={112} />
      <Tap x={195} y={SHEET.topic} at={136} />
      <Tap x={195} y={SHEET.pdf} at={236} />
    </Phone>
  );
};

const SubmitScene: React.FC<{len: number}> = () => {
  const f = useCurrentFrame();
  const tapAt = 40;
  const sheet = 1 - ramp(f, 96, 110);
  const loading = f >= tapAt + 6 && f < 96 ? f : undefined;
  const notes = f >= 104 ? [newNote('submitted'), ...OLD] : OLD;
  const draft = ramp(f, 160, 172);
  return (
    <>
      <Phone>
        <NotesPage tab={0} notes={notes} glows={[0, draft * (1 - ramp(f, 300, 320))]} />
        {sheet > 0 && <NewNoteSheet appear={sheet} cls="BASIC 2 · MATHEMATICS" week="Week 4" topic={TOPIC} picked submit={press(f, tapAt)} loading={loading} />}
        <Snack text="Sent to your admin for approval." appear={ramp(f, 108, 118) * (1 - ramp(f, 200, 210))} bottom={90} />
        <Tap x={285} y={SHEET.buttons} at={tapAt} />
      </Phone>
      <Callout x={140} y={1010} a={draft} text="Save draft keeps it here, to finish later" icon={<Icon name="edit_note" size={40} color="#F6C453" />} />
    </>
  );
};

const StatusScene: React.FC<{len: number}> = () => {
  const f = useCurrentFrame();
  const returned = f >= 110;
  const n = newNote(returned ? 'returned' : 'submitted');
  const glow = Math.max(ramp(f, 12, 24) * (1 - ramp(f, 90, 104)), ramp(f, 116, 128) * (1 - ramp(f, 196, 206)));
  const openAt = 214;
  const sheet = ramp(f, openAt + 6, openAt + 20);
  const againAt = 300;
  const done = f >= againAt + 8;
  return (
    <Phone>
      <NotesPage tab={0} notes={[done ? newNote('submitted') : n, ...OLD]} glows={[glow]} />
      {sheet > 0 && <NoteSheet appear={sheet * (1 - ramp(f, againAt + 6, againAt + 18))} n={n} pressed={press(f, againAt)} />}
      <Snack text="Sent to your admin for approval." appear={ramp(f, againAt + 16, againAt + 26)} bottom={90} />
      <Tap x={195} y={LIST_TOP + 60} at={openAt} />
      <Tap x={195} y={PHONE_H - STATUS_H - 26 - 28} at={againAt} />
    </Phone>
  );
};

const ApprovedScene: React.FC<{len: number}> = () => {
  const f = useCurrentFrame();
  const approved = f >= 30;
  const n = newNote(approved ? 'approved' : 'submitted');
  const openAt = 100;
  return (
    <Phone>
      <NotesPage tab={0} notes={[n, ...OLD]} glows={[ramp(f, 30, 42) * (1 - ramp(f, 90, 100))]} />
      <NoteSheet appear={ramp(f, openAt + 6, openAt + 20)} n={n} />
      <Tap x={195} y={LIST_TOP + 50} at={openAt} />
    </Phone>
  );
};

const QuizScene: React.FC<{len: number}> = () => {
  const f = useCurrentFrame();
  const openAt = 60;
  const page = ramp(f, openAt + 8, openAt + 22);
  const approveAt = 156;
  const removeAt = 236;
  const scroll = 300 * ramp(f, 186, 214) * (1 - ramp(f, 268, 292));
  const qs = QUESTIONS.map((q, i) => ({...q, status: i === 0 && f >= approveAt + 4 ? 'active' : i === 1 && f >= removeAt + 4 ? 'removed' : q.status})) as Q[];
  return (
    <Phone>
      <NotesPage tab={0} notes={[newNote('approved'), ...OLD]} />
      <NoteSheet appear={1} n={newNote('approved')} rowGlow={ramp(f, 30, 40) * (1 - ramp(f, openAt + 4, openAt + 10))} />
      {page > 0 && (
        <div style={{position: 'absolute', inset: 0, opacity: page, transform: `translateX(${(1 - page) * 60}px)`}}>
          <QuizPage qs={qs} scroll={scroll} heroGlow={ramp(f, 296, 308)} pressA={press(f, approveAt)} pressR={press(f, removeAt)} />
        </div>
      )}
      <Tap x={195} y={690} at={openAt} />
      <Tap x={215} y={578} at={approveAt} />
      <Tap x={305} y={576} at={removeAt} />
    </Phone>
  );
};

const Outro: React.FC<{len: number}> = ({len}) => (
  <OutroCard len={len} steps={['Tap New lesson note', 'Fill it in and pick the PDF', 'Submit, then check the quiz']}>
    <NotesPage tab={0} notes={[newNote('approved'), ...OLD]} />
  </OutroCard>
);

export const SCENES: SceneDef[] = [
  {id: 'intro', Screen: Intro},
  {id: 'home', caption: ['Step 1', 'Open Lesson notes'], Screen: Home},
  {id: 'tabs', caption: ['Good to know', 'Two tabs'], Screen: Tabs},
  {id: 'new', caption: ['Step 2', 'Tap New lesson note'], Screen: NewScene},
  {id: 'form', caption: ['Step 3', 'Fill it in'], Screen: FormScene},
  {id: 'submit', caption: ['Step 4', 'Tap Submit'], Screen: SubmitScene},
  {id: 'status', caption: ['Step 5', 'Follow its progress'], Screen: StatusScene},
  {id: 'approved', caption: ['Good to know', 'Approved notes are locked'], Screen: ApprovedScene},
  {id: 'quiz', caption: ['Step 6', 'Check the quiz questions'], Screen: QuizScene},
  {id: 'outro', extra: 40, Screen: Outro},
];

export const teacherLessonNotes = {
  id: 'teacher-lesson-notes',
  scenes: SCENES,
  durations,
  script,
  frames: totalFrames(SCENES, durations, script),
};

