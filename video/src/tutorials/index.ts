// Every tutorial video. Add new ones here; the id is also the voice folder
// (public/voice/<id>/) and the output file name (out/<id>.mp4).
import {teacherScores} from './teacher-scores';
import {teacherAttendance} from './teacher-attendance';
import {teacherBehaviour} from './teacher-behaviour';
import {teacherLessonNotes} from './teacher-lesson-notes';
import {parentResults} from './parent-results';
import {parentFees} from './parent-fees';
import {parentProfiles} from './parent-profiles';
import {parentQuiz} from './parent-quiz';
import {adminStudents} from './admin-students';
import {adminStaff} from './admin-staff';
import {adminResults} from './admin-results';
import {adminLessonNotes} from './admin-lesson-notes';
import {adminAlerts} from './admin-alerts';

export const TUTORIALS = [teacherScores, teacherAttendance, teacherBehaviour, teacherLessonNotes, parentResults, parentFees, parentProfiles, parentQuiz, adminStudents, adminStaff, adminResults, adminLessonNotes, adminAlerts];
