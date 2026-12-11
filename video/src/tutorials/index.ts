// Every tutorial video. Add new ones here; the id is also the voice folder
// (public/voice/<id>/) and the output file name (out/<id>.mp4).
import {teacherScores} from './teacher-scores';
import {teacherAttendance} from './teacher-attendance';
import {teacherBehaviour} from './teacher-behaviour';
import {teacherLessonNotes} from './teacher-lesson-notes';

export const TUTORIALS = [teacherScores, teacherAttendance, teacherBehaviour, teacherLessonNotes];
