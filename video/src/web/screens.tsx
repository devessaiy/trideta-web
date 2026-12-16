// Trideta screens posed for the Skynex website (stills) and the website film.
// Same components as the tutorials, so they match the app; all data is the
// tutorials' demo school (Sunrise Model School), never a real school.
import React from 'react';
import {AdminHome, AlertsScreen, BroadsheetScreen, ReportCardsScreen, StudentsScreen} from '../admin-screens';
import {ParentHome, QuizHub, QuizResult, ReceiptScreen, RecordsScreen, WardsScreen} from '../parent-screens';
import {PHONE_H, PHONE_W, STATUS_H, StatusBar} from '../screens';
import {TD} from '../theme';
import {ROBOTO} from '../ui';

export const BEZEL = 11;
export const FRAME_W = PHONE_W + BEZEL * 2; // 412
export const FRAME_H = PHONE_H + BEZEL * 2; // 822

/** A phone at its natural size (412 x 822); place and scale it from outside. */
export const PhoneFrame: React.FC<{children: React.ReactNode; shadow?: boolean}> = ({children, shadow = true}) => (
  <div
    style={{
      width: FRAME_W,
      height: FRAME_H,
      background: '#111214',
      borderRadius: 58,
      padding: BEZEL,
      boxSizing: 'border-box',
      boxShadow: shadow ? '0 30px 80px rgba(20,20,40,0.22)' : undefined,
    }}
  >
    <div style={{width: PHONE_W, height: PHONE_H, background: TD.bg, borderRadius: 47, overflow: 'hidden', position: 'relative', fontFamily: ROBOTO}}>
      <StatusBar />
      <div style={{position: 'absolute', top: STATUS_H, left: 0, right: 0, bottom: 0}}>{children}</div>
    </div>
  </div>
);

export type ShotId =
  | 'admin-home'
  | 'students'
  | 'broadsheet'
  | 'report-cards'
  | 'alerts'
  | 'parent-home'
  | 'children'
  | 'results'
  | 'fees'
  | 'receipt'
  | 'quiz'
  | 'quiz-result';

export const SHOTS: Record<ShotId, React.FC> = {
  'admin-home': () => <AdminHome />,
  students: () => <StudentsScreen />,
  broadsheet: () => <BroadsheetScreen picked published />,
  'report-cards': () => <ReportCardsScreen />,
  alerts: () => <AlertsScreen fresh={1} />,
  'parent-home': () => <ParentHome />,
  children: () => <WardsScreen />,
  results: () => <RecordsScreen tab={0} />,
  fees: () => <RecordsScreen tab={1} />,
  receipt: () => <ReceiptScreen />,
  quiz: () => <QuizHub />,
  'quiz-result': () => <QuizResult />,
};
