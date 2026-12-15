// Admin: review teachers' lesson notes (lib/screens/admin/lesson_note_review_screen.dart).
import React from 'react';
import {useCurrentFrame} from 'remotion';
import durations from './durations.json';
import script from './script.json';
import {Snack, Tap, ramp} from '../../ui';
import {AdminHome, NOTE_Y, NotePdf, NoteSheet, NotesReview, ReturnSheet, adminTileY} from '../../admin-screens';
import {Layer, blink, pulse, typed} from '../../anim';
import {Intro as IntroCard, Outro as OutroCard, Phone, SceneDef, totalFrames} from '../../kit';

const HOME_SCROLL = 260;
// Buttons at the bottom of the note sheet.
const RETURN_XY: [number, number] = [110, 712];
const APPROVE_XY: [number, number] = [282, 712];
const OPEN_Y = 555;

const Intro: React.FC<{len: number}> = ({len}) => (
  <IntroCard len={len} kicker="TRIDETA · FOR ADMINS" title="Approve lesson notes">
    <NotesReview />
  </IntroCard>
);

const Open: React.FC<{len: number}> = () => {
  const f = useCurrentFrame();
  const scroll = HOME_SCROLL * ramp(f, 10, 40);
  const tileAt = 120;
  return (
    <Phone>
      <AdminHome scroll={scroll} glow="notes" on={pulse(f, 44, tileAt + 4)} />
      <Layer a={ramp(f, tileAt + 8, tileAt + 20)}>
        <NotesReview listGlow={pulse(f, 150, 270)} />
      </Layer>
      <Tap x={195} y={adminTileY('notes') - HOME_SCROLL} at={tileAt} />
    </Phone>
  );
};

const Read: React.FC<{len: number}> = () => {
  const f = useCurrentFrame();
  const openAt = 100;
  const pdf = ramp(f, openAt + 8, openAt + 20) * (1 - ramp(f, 196, 208));
  return (
    <Phone>
      <NotesReview />
      <NoteSheet appear={ramp(f, 22, 34)} openGlow={pulse(f, 50, openAt + 4)} />
      <Layer a={pdf}>
        <NotePdf />
      </Layer>
      <Tap x={195} y={NOTE_Y(0)} at={16} />
      <Tap x={195} y={OPEN_Y} at={openAt} />
    </Phone>
  );
};

const Approve: React.FC<{len: number}> = () => {
  const f = useCurrentFrame();
  const tapAt = 90;
  const sheet = 1 - ramp(f, tapAt + 8, tapAt + 18);
  return (
    <Phone>
      <NotesReview count={f >= tapAt + 10 ? 2 : 3} done={f >= tapAt + 10 ? 1 : 0} />
      {sheet > 0 && <NoteSheet appear={sheet} pressed="approve" btnGlow={f < tapAt ? pulse(f, 20, tapAt + 4) : f < tapAt + 6 ? 1 : 0} />}
      <Snack text="Approved." appear={ramp(f, tapAt + 14, tapAt + 24)} bottom={24} />
      <Tap x={APPROVE_XY[0]} y={APPROVE_XY[1]} at={tapAt} />
    </Phone>
  );
};

const COMMENT = 'Please add evaluation questions at the end.';
const Return: React.FC<{len: number}> = () => {
  const f = useCurrentFrame();
  const noteAt = 14;
  const retAt = 70;
  const sendAt = 220;
  const note = ramp(f, noteAt + 6, noteAt + 18) * (1 - ramp(f, retAt + 6, retAt + 16));
  const ret = ramp(f, retAt + 10, retAt + 22) * (1 - ramp(f, sendAt + 8, sendAt + 18));
  return (
    <Phone>
      <NotesReview count={f >= sendAt + 10 ? 1 : 2} done={f >= sendAt + 10 ? 2 : 1} />
      {note > 0 && <NoteSheet appear={note} note={1} pressed="return" btnGlow={f < retAt ? pulse(f, 30, retAt + 4) : f < retAt + 6 ? 1 : 0} />}
      {ret > 0 && <ReturnSheet appear={ret} note={1} text={typed(COMMENT, f, 104, 2)} caret={blink(f)} pressed={f >= sendAt && f < sendAt + 6 ? 1 : 0} />}
      <Snack text="Returned to the teacher." appear={ramp(f, sendAt + 14, sendAt + 24)} bottom={24} />
      <Tap x={195} y={NOTE_Y(0)} at={noteAt} />
      <Tap x={RETURN_XY[0]} y={RETURN_XY[1]} at={retAt} />
      <Tap x={195} y={SEND_Y} at={sendAt} />
    </Phone>
  );
};
const SEND_Y = 712;

const Quiz: React.FC<{len: number}> = () => {
  const f = useCurrentFrame();
  return (
    <Phone>
      <NotesReview count={1} done={2} quizGlow={pulse(f, 20, 360)} />
    </Phone>
  );
};

const Outro: React.FC<{len: number}> = ({len}) => (
  <OutroCard len={len} steps={['Open Lesson Note Approvals', 'Read each note', 'Approve or return it']}>
    <NotesReview />
  </OutroCard>
);

export const SCENES: SceneDef[] = [
  {id: 'intro', Screen: Intro},
  {id: 'open', caption: ['Step 1', 'Open Lesson Note Approvals'], Screen: Open},
  {id: 'read', caption: ['Step 2', 'Read the note'], Screen: Read},
  {id: 'approve', caption: ['Step 3', 'Approve it'], Screen: Approve},
  {id: 'return', caption: ['Or', 'Return it with a comment'], Screen: Return},
  {id: 'quiz', caption: ['Good to know', 'AI quiz questions'], Screen: Quiz},
  {id: 'outro', extra: 40, Screen: Outro},
];

export const adminLessonNotes = {id: 'admin-lesson-notes', scenes: SCENES, durations, script, frames: totalFrames(SCENES, durations, script)};
