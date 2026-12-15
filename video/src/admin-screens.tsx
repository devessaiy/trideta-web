// Admin app screens, rebuilt from lib/dashboard.dart, lib/widgets/admin_bottom_nav_bar.dart
// and lib/screens/admin/** (light mode, fictional school). Sizes are Flutter logical
// pixels; y values are measured from the top of the app area (below the status bar).
import React from 'react';
import {TD} from './theme';
import {Avatar, Button, Card, Chip, Group, H, Header, Icon, Label, Pill, Segmented, Sheet, T, Tag, TextBox, U} from './ui';
import {IconName} from './icons';
import {Glow, SCHOOL, SUBJECTS} from './parent-screens';

export const APP_H = 770;

// ---------------- bottom navigation ----------------

const NAV: IconName[] = ['home', 'people_alt', 'campaign', 'settings'];
export const adminNavXY = (i: number): [number, number] => [58 + 8 + 30 + i * 66, APP_H - 14 - 36];

export const AdminNav: React.FC<{index: number}> = ({index}) => (
  <div style={{position: 'absolute', left: 0, right: 0, bottom: 14, display: 'flex', justifyContent: 'center'}}>
    <div style={{display: 'flex', gap: 6, padding: 8, background: '#fff', borderRadius: 32, boxShadow: '0 8px 28px rgba(0,0,0,0.10)'}}>
      {NAV.map((n, i) => (
        <div key={n} style={{width: 60, height: 56, borderRadius: 22, background: i === index ? TD.ink : 'transparent', display: 'flex', alignItems: 'center', justifyContent: 'center'}}>
          <Icon name={n} size={24} color={i === index ? TD.onInk : TD.ink} />
        </div>
      ))}
    </div>
  </div>
);

const Search: React.FC<{hint: string}> = ({hint}) => (
  <div style={{height: 52, borderRadius: 26, background: TD.card, display: 'flex', alignItems: 'center', gap: 10, padding: '0 18px'}}>
    <Icon name="search" size={22} color={TD.muted} />
    <T size={15} weight={400} color={TD.muted}>
      {hint}
    </T>
  </div>
);

const PageTitle: React.FC<{title: string; subtitle?: string}> = ({title, subtitle}) => (
  <div style={{marginBottom: 14}}>
    <H size={30}>{title}</H>
    {subtitle && (
      <U size={13.5} style={{marginTop: 4}}>
        {subtitle}
      </U>
    )}
  </div>
);

// ---------------- Home ----------------

export type AdminTile = 'finance' | 'staff' | 'scores' | 'behaviour' | 'broadsheet' | 'curriculum' | 'notes' | 'cards';
const TILES: [AdminTile | null, IconName, string, string][] = [
  [null, 'account_balance_wallet', 'ADMINISTRATIVE & FINANCE', ''],
  ['finance', 'account_balance_wallet', 'Finance Centre', 'Manage School Finance here!'],
  ['staff', 'badge', 'Staff Directory', 'Manage teachers & other staff'],
  [null, 'edit_document', 'ACADEMIC & RESULTS', ''],
  ['scores', 'edit_document', 'Enter Subject Scores', 'Input CA and Exam scores here'],
  ['behaviour', 'psychology_alt', 'Performance overview', 'Add behavior & Form Master comments'],
  ['broadsheet', 'table_chart', 'Master Broadsheet', 'Compute and publish term results'],
  ['curriculum', 'folder_copy', 'Curriculum Documents', 'Send syllabus & scheme of work to teachers'],
  ['notes', 'fact_check', 'Lesson Note Approvals', 'Review lesson notes sent by teachers'],
  ['cards', 'print', 'Report Cards', 'Generate & Print Report Cards.'],
];
const PASTELS = [TD.mint, TD.yellow, TD.blue, TD.purple, TD.red];
const HOME_TOP = 12 + 48 + 22 + 112 + 8; // header, gap, session card, gap
const TILE_H = 76;
const LABEL_H = 43;
/** Centre y of a home tile (before scrolling). */
export const adminTileY = (t: AdminTile) => {
  let y = HOME_TOP;
  for (const [id] of TILES) {
    if (id === null) {
      y += LABEL_H;
      continue;
    }
    if (id === t) return y + TILE_H / 2;
    y += TILE_H + 8;
  }
  return y;
};

export const AdminHome: React.FC<{glow?: AdminTile; on?: number; scroll?: number}> = ({glow, on = 0, scroll = 0}) => {
  let pastel = 0;
  return (
    <div style={{position: 'absolute', inset: 0, overflow: 'hidden'}}>
      <div style={{padding: '12px 20px 0', transform: `translateY(${-scroll}px)`}}>
        <div style={{display: 'flex', alignItems: 'center', gap: 12}}>
          <div style={{width: 48, height: 48, borderRadius: 24, background: TD.mint, display: 'flex', alignItems: 'center', justifyContent: 'center'}}>
            <H size={20}>S</H>
          </div>
          <div style={{flex: 1}}>
            <U size={13}>System Administrator</U>
            <H size={20}>{SCHOOL}</H>
          </div>
        </div>
        <div style={{height: 22}} />
        <div style={{background: TD.mint, borderRadius: 32, padding: 20, height: 112, boxSizing: 'border-box', display: 'flex', alignItems: 'center'}}>
          <div style={{flex: 1}}>
            <T size={11.5} weight={700} style={{letterSpacing: 1}}>
              CURRENT SESSION
            </T>
            <H size={28} style={{marginTop: 6}}>
              2026/2027
            </H>
            <U size={13.5}>First Term</U>
          </div>
          <Chip icon="calendar_month" />
        </div>
        <div style={{height: 8}} />
        {TILES.map(([id, icon, title, sub]) =>
          id === null ? (
            <Label key={title} text={title} />
          ) : (
            <Glow key={id} on={glow === id ? on : 0} style={{marginBottom: 8}}>
              <Card color={PASTELS[pastel++ % 5]} icon={icon} title={title} subtitle={sub} style={{marginBottom: 0, height: TILE_H, boxSizing: 'border-box'}} />
            </Glow>
          ),
        )}
      </div>
      <AdminNav index={0} />
    </div>
  );
};

// ---------------- Students ----------------

export const CLASSES: [string, string, number][] = [
  ['BASIC 1', 'Mrs Ngozi Eze', 32],
  ['BASIC 2', 'Mr Femi Ade', 30],
  ['BASIC 3', 'Mrs Hauwa Musa', 29],
  ['JSS 1', 'Mr Chidi Obi', 41],
];
export const ADMIT_XY: [number, number] = [105, 12 + 30 + 4 + 18 + 14 + 52 + 16 + 112 + 4 + 62];

export const StudentsScreen: React.FC<{admitGlow?: number; heroGlow?: number}> = ({admitGlow = 0, heroGlow = 0}) => (
  <div style={{position: 'absolute', inset: 0, overflow: 'hidden'}}>
    <div style={{padding: '12px 20px 0'}}>
      <PageTitle title="Students" subtitle="Admissions, classes and records" />
      <Search hint="Search all students" />
      <div style={{height: 16}} />
      <Glow on={heroGlow}>
        <div style={{background: TD.mint, borderRadius: TD.rCard, padding: 20, height: 112, boxSizing: 'border-box', display: 'flex', alignItems: 'center'}}>
          <div style={{flex: 1}}>
            <U size={13}>Enrolled</U>
            <H size={34} style={{marginTop: 2}}>
              248
            </H>
            <U size={13}>130 boys · 118 girls</U>
          </div>
          <Pill small text="Active" bg={TD.card} />
        </div>
      </Glow>
      <div style={{display: 'flex', gap: 10, marginTop: 4}}>
        {(
          [
            ['person_add', 'Admit student', 'Enrol a new student', TD.yellow, admitGlow],
            ['badge', 'ID cards', 'Make student ID cards', TD.blue, 0],
          ] as [IconName, string, string, string, number][]
        ).map(([ic, t, s, bg, g]) => (
          <Glow key={t} on={g} style={{flex: 1}}>
            <div style={{background: bg, borderRadius: TD.rCard, padding: 16}}>
              <Chip icon={ic} size={44} />
              <T size={15.5} style={{marginTop: 14}}>
                {t}
              </T>
              <U size={12.5} style={{marginTop: 2}}>
                {s}
              </U>
            </div>
          </Glow>
        ))}
      </div>
      <Label text="Classes" />
      {CLASSES.map(([c, fm, n], i) => (
        <div key={c} style={{background: PASTELS[i % 5], borderRadius: TD.rCard, padding: '14px 16px', display: 'flex', alignItems: 'center', gap: 14, marginBottom: 8}}>
          <Chip icon="class" />
          <div style={{flex: 1}}>
            <T size={15.5}>{c}</T>
            <U size={13}>{fm}</U>
          </div>
          <Pill text={String(n)} />
        </div>
      ))}
    </div>
    <AdminNav index={1} />
  </div>
);

// ---------------- Admit student form ----------------

const Section: React.FC<{title: string; children: React.ReactNode}> = ({title, children}) => (
  <div style={{background: TD.card, borderRadius: TD.rCard, padding: 16, marginBottom: 14}}>
    <H size={16} style={{marginBottom: 12}}>
      {title}
    </H>
    {children}
  </div>
);
const Gap = () => <div style={{height: 10}} />;

export type AdmitState = {
  cls?: string;
  first?: string;
  last?: string;
  gender?: number;
  parent?: string;
  phone?: string;
  pwd?: string;
  pwd2?: string;
  focus?: string;
  caret?: boolean;
  pressed?: number;
};

export const AdmitForm: React.FC<{scroll?: number; s: AdmitState; classGlow?: number; idGlow?: number}> = ({scroll = 0, s, classGlow = 0, idGlow = 0}) => (
  <div style={{position: 'absolute', inset: 0, display: 'flex', flexDirection: 'column', background: TD.bg}}>
    <Header title="Admit student" />
    <div style={{flex: 1, overflow: 'hidden'}}>
      <div style={{padding: '8px 20px 0', transform: `translateY(${-scroll}px)`}}>
        <div style={{display: 'flex', flexDirection: 'column', alignItems: 'center', marginBottom: 16}}>
          <div style={{width: 92, height: 92, borderRadius: 46, background: TD.card, display: 'flex', alignItems: 'center', justifyContent: 'center'}}>
            <Icon name="photo_camera" size={32} color={TD.muted} />
          </div>
          <U size={12.5} style={{marginTop: 8}}>
            Tap the circle to add a passport photo
          </U>
          <Glow on={idGlow} r={18} style={{marginTop: 10}}>
            <div style={{background: TD.blue, borderRadius: 18, padding: '8px 16px', textAlign: 'center'}}>
              <T size={10.5} weight={700} style={{letterSpacing: 1}}>
                ADMISSION NUMBER
              </T>
              <H size={18}>SMS/2026/0249</H>
            </div>
          </Glow>
        </div>
        <Section title="Academic setup">
          <Glow on={classGlow} r={16}>
            <TextBox label="Class" value={s.cls ?? ''} trailing="expand_more" focused={s.focus === 'cls'} bg={TD.bg} />
          </Glow>
          <Gap />
          <TextBox label="Admission year" value="2026" trailing="expand_more" bg={TD.bg} />
        </Section>
        <Section title="Student biodata">
          <TextBox label="First Name" value={s.first ?? ''} focused={s.focus === 'first'} caret={s.caret && s.focus === 'first'} bg={TD.bg} />
          <Gap />
          <TextBox label="Middle Name" value="" bg={TD.bg} />
          <Gap />
          <TextBox label="Surname (Last Name)" value={s.last ?? ''} focused={s.focus === 'last'} caret={s.caret && s.focus === 'last'} bg={TD.bg} />
          <Gap />
          <TextBox label="Date of Birth" value="14/03/2019" trailing="calendar_month" bg={TD.bg} />
          <Gap />
          <U size={13} style={{marginBottom: 6}}>
            Gender
          </U>
          <Segmented labels={['Male', 'Female']} index={s.gender ?? 0} />
        </Section>
        <Section title="Parent / guardian">
          <Segmented labels={['Email login', 'Phone login']} index={1} />
          <Gap />
          <TextBox label="Parent Full Name" value={s.parent ?? ''} focused={s.focus === 'parent'} caret={s.caret && s.focus === 'parent'} bg={TD.bg} />
          <Gap />
          <TextBox label="Login Phone Number" value={s.phone ?? ''} focused={s.focus === 'phone'} caret={s.caret && s.focus === 'phone'} bg={TD.bg} />
          <U size={12} style={{margin: '6px 4px 0'}}>
            Parents will log in with this number exactly as entered.
          </U>
          <Gap />
          <TextBox label="Create Parent Password" value={s.pwd ?? ''} trailing="visibility_off" focused={s.focus === 'pwd'} bg={TD.bg} />
          <Gap />
          <TextBox label="Confirm Password" value={s.pwd2 ?? ''} trailing="visibility_off" focused={s.focus === 'pwd2'} bg={TD.bg} />
        </Section>
        <div style={{height: 14}} />
        <Button label="Admit student" icon="check_circle" pressed={s.pressed ?? 0} />
        <div style={{height: 60}} />
      </div>
    </div>
  </div>
);

/** Class picker (bottom sheet). */
export const ClassSheet: React.FC<{appear: number; picked?: number}> = ({appear, picked}) => (
  <Sheet appear={appear}>
    <H size={20} style={{marginBottom: 12}}>
      Class
    </H>
    <Group>
      {CLASSES.map(([c], i) => (
        <div key={c} style={{display: 'flex', alignItems: 'center', padding: '14px 18px', background: picked === i ? TD.mint : 'transparent'}}>
          <T size={15.5} style={{flex: 1}}>
            {c}
          </T>
          {picked === i && <Icon name="check_circle" size={22} />}
        </div>
      ))}
    </Group>
  </Sheet>
);

// ---------------- Staff ----------------

const STAFF: [string, string, string][] = [
  ['Mrs Ngozi Eze', 'Teacher · BASIC 1', TD.mint],
  ['Mr Femi Ade', 'Teacher · BASIC 2', TD.yellow],
  ['Mrs Hauwa Musa', 'Teacher · BASIC 3', TD.blue],
  ['Mr Tayo Bello', 'Bursar', TD.purple],
];
export const ADD_STAFF_Y = 12 + 30 + 4 + 18 + 14 + 52 + 16 + 38;

export const StaffScreen: React.FC<{addGlow?: number}> = ({addGlow = 0}) => (
  <div style={{position: 'absolute', inset: 0, display: 'flex', flexDirection: 'column'}}>
    <Header title="Staff" />
    <div style={{padding: '0 20px'}}>
      <Search hint="Search name or role" />
      <div style={{height: 16}} />
      <Glow on={addGlow}>
        <div style={{background: TD.yellow, borderRadius: TD.rCard, padding: '14px 16px', display: 'flex', alignItems: 'center', gap: 14}}>
          <Chip icon="person_add" />
          <div style={{flex: 1}}>
            <T size={15.5}>Add a staff member</T>
            <U size={13}>Teacher, bursar or principal</U>
          </div>
          <Pill small text="Add" icon="add" />
        </div>
      </Glow>
      <Label text="Team" />
      <Group>
        {STAFF.map(([n, r], i) => (
          <div key={n} style={{display: 'flex', alignItems: 'center', gap: 14, padding: '12px 16px'}}>
            <Avatar name={n.split(' ')[1]} size={42} i={i} />
            <div style={{flex: 1}}>
              <T size={15.5}>{n}</T>
              <U size={13}>{r}</U>
            </div>
            <Icon name="chevron_right" size={22} color={TD.muted} />
          </div>
        ))}
      </Group>
    </div>
  </div>
);

export type StaffState = {role?: number; title?: string; first?: string; last?: string; phone?: string; email?: string; pwd?: string; pwd2?: string; focus?: string; caret?: boolean; pressed?: number};

export const AddStaffForm: React.FC<{scroll?: number; s: StaffState; roleGlow?: number}> = ({scroll = 0, s, roleGlow = 0}) => (
  <div style={{position: 'absolute', inset: 0, display: 'flex', flexDirection: 'column', background: TD.bg}}>
    <Header title="Add staff" />
    <div style={{flex: 1, overflow: 'hidden'}}>
      <div style={{padding: '8px 20px 0', transform: `translateY(${-scroll}px)`}}>
        <div style={{display: 'flex', alignItems: 'center', gap: 16, background: TD.card, borderRadius: TD.rCard, padding: 16, marginBottom: 14}}>
          <div style={{width: 72, height: 72, borderRadius: 36, background: TD.bg, display: 'flex', alignItems: 'center', justifyContent: 'center'}}>
            <Icon name="photo_camera" size={28} color={TD.muted} />
          </div>
          <div style={{flex: 1}}>
            <T size={15.5}>Staff photo</T>
            <U size={12.5}>Tap to add a clear face photo. It appears on their staff ID.</U>
          </div>
        </div>
        <Section title="Job">
          <U size={13} style={{marginBottom: 6}}>
            Role
          </U>
          <Glow on={roleGlow} r={26}>
            <Segmented labels={['Teacher', 'Bursar', 'Principal']} index={s.role ?? 0} />
          </Glow>
          <Gap />
          <TextBox label="Title (e.g. Head of Science)" value={s.title ?? ''} focused={s.focus === 'title'} caret={s.caret && s.focus === 'title'} bg={TD.bg} />
        </Section>
        <Section title="Personal details">
          <TextBox label="First name" value={s.first ?? ''} focused={s.focus === 'first'} caret={s.caret && s.focus === 'first'} bg={TD.bg} />
          <Gap />
          <TextBox label="Last name" value={s.last ?? ''} focused={s.focus === 'last'} caret={s.caret && s.focus === 'last'} bg={TD.bg} />
          <Gap />
          <TextBox label="Phone number" value={s.phone ?? ''} focused={s.focus === 'phone'} caret={s.caret && s.focus === 'phone'} bg={TD.bg} />
        </Section>
        <Section title="Sign-in">
          <TextBox label="Email address" value={s.email ?? ''} focused={s.focus === 'email'} caret={s.caret && s.focus === 'email'} bg={TD.bg} />
          <Gap />
          <TextBox label="Password" value={s.pwd ?? ''} trailing="visibility_off" focused={s.focus === 'pwd'} bg={TD.bg} />
          <Gap />
          <TextBox label="Confirm password" value={s.pwd2 ?? ''} trailing="visibility_off" focused={s.focus === 'pwd2'} bg={TD.bg} />
        </Section>
        <div style={{height: 6}} />
        <Button label="Add staff" icon="person_add" pressed={s.pressed ?? 0} />
        <div style={{height: 60}} />
      </div>
    </div>
  </div>
);

// ---------------- Broadsheet ----------------

export const BROAD: [string, number, number, string][] = [
  ['Aisha Bello', 712, 71.2, '4th'],
  ['Chinedu Okafor', 786, 78.6, '1st'],
  ['Fatima Yusuf', 745, 74.5, '2nd'],
  ['David Ogun', 731, 73.1, '3rd'],
  ['Grace Eze', 688, 68.8, '5th'],
  ['Ibrahim Sani', 652, 65.2, '6th'],
];

export const BroadsheetScreen: React.FC<{picked?: boolean; tableGlow?: number; published?: boolean; pressed?: number; btnGlow?: number}> = ({
  picked,
  tableGlow = 0,
  published,
  pressed = 0,
  btnGlow = 0,
}) => (
  <div style={{position: 'absolute', inset: 0, display: 'flex', flexDirection: 'column'}}>
    <Header title="Broadsheet" />
    <div style={{padding: '0 20px', flex: 1}}>
      <div style={{display: 'flex', gap: 8, marginBottom: 12}}>
        <Pill small text="2026/2027" />
        <Pill small text="First Term" />
      </div>
      <TextBox label="Class" value={picked ? 'BASIC 2' : 'Pick a class'} trailing="expand_more" />
      {picked && (
        <>
          <div style={{display: 'flex', alignItems: 'center', margin: '14px 0 8px'}}>
            <H size={18} style={{flex: 1}}>
              BASIC 2 · 30 students
            </H>
            {published && <Tag text="Published and locked" tone="success" icon="lock" />}
          </div>
          <Glow on={tableGlow} r={22}>
            <div style={{background: TD.card, borderRadius: 22, overflow: 'hidden'}}>
              <div style={{display: 'flex', padding: '12px 14px', background: TD.chip}}>
                {['Name', 'Total', 'Avg', 'Pos'].map((h, i) => (
                  <T key={h} size={12.5} weight={700} style={{flex: i === 0 ? 2.4 : 1, textAlign: i === 0 ? 'left' : 'center'}}>
                    {h}
                  </T>
                ))}
              </div>
              {BROAD.map(([n, t, a, p], r) => (
                <div key={n} style={{display: 'flex', padding: '12px 14px', borderTop: r ? `1px solid ${TD.line}` : 'none'}}>
                  <T size={13.5} weight={500} style={{flex: 2.4}}>
                    {n}
                  </T>
                  <T size={13.5} weight={500} style={{flex: 1, textAlign: 'center'}}>
                    {String(t)}
                  </T>
                  <T size={13.5} weight={500} style={{flex: 1, textAlign: 'center'}}>
                    {a.toFixed(1)}
                  </T>
                  <T size={13.5} weight={700} style={{flex: 1, textAlign: 'center'}}>
                    {p}
                  </T>
                </div>
              ))}
            </div>
          </Glow>
        </>
      )}
    </div>
    {picked && (
      <div style={{padding: '8px 20px 14px'}}>
        <Glow on={btnGlow} r={999}>
          {published ? (
            <div style={{height: 56, borderRadius: 999, background: TD.mint, display: 'flex', alignItems: 'center', justifyContent: 'center', gap: 8}}>
              <Icon name="lock" size={20} color={TD.success} />
              <T size={16} weight={600} color={TD.success}>
                Published
              </T>
            </div>
          ) : (
            <Button label="Compute and publish" icon="table_chart" pressed={pressed} />
          )}
        </Glow>
      </div>
    )}
  </div>
);
export const PUBLISH_BTN_Y = APP_H - 14 - 28;

/** Confirm dialog with two buttons. */
export const ConfirmDialog: React.FC<{appear: number; icon: IconName; title: string; message: string; ok: string; danger?: boolean; pressed?: number}> = ({
  appear,
  icon,
  title,
  message,
  ok,
  danger,
  pressed = 0,
}) =>
  appear <= 0 ? null : (
    <div style={{position: 'absolute', inset: 0, background: `rgba(0,0,0,${0.36 * appear})`, display: 'flex', alignItems: 'center', justifyContent: 'center', padding: 24}}>
      <div style={{background: TD.bg, borderRadius: 32, padding: '24px 20px 18px', width: '100%', opacity: appear, transform: `scale(${0.92 + 0.08 * appear})`}}>
        <Chip icon={icon} size={52} bg={danger ? TD.red : TD.blue} color={danger ? TD.danger : TD.info} />
        <H size={20} style={{marginTop: 14}}>
          {title}
        </H>
        <U size={13.5} style={{marginTop: 8, lineHeight: 1.45}}>
          {message}
        </U>
        <div style={{display: 'flex', gap: 10, marginTop: 18}}>
          <div style={{flex: 1, height: 52, borderRadius: 999, background: TD.card, display: 'flex', alignItems: 'center', justifyContent: 'center'}}>
            <T size={15} weight={600}>
              Cancel
            </T>
          </div>
          <div style={{flex: 1.4, transform: `scale(${pressed ? 0.96 : 1})`}}>
            <div style={{height: 52, borderRadius: 999, background: danger ? TD.danger : TD.ink, display: 'flex', alignItems: 'center', justifyContent: 'center'}}>
              <T size={15} weight={600} color="#fff">
                {ok}
              </T>
            </div>
          </div>
        </div>
      </div>
    </div>
  );

// ---------------- Report cards ----------------

export const ReportCardsScreen: React.FC<{downloadGlow?: number; rowGlow?: number}> = ({downloadGlow = 0, rowGlow = 0}) => (
  <div style={{position: 'absolute', inset: 0, display: 'flex', flexDirection: 'column'}}>
    <Header title="Report cards" />
    <div style={{padding: '0 20px'}}>
      <TextBox label="Class" value="BASIC 2" trailing="expand_more" />
      <div style={{height: 12}} />
      <div style={{background: TD.mint, borderRadius: TD.rCard, padding: '14px 16px', display: 'flex', alignItems: 'center', gap: 14}}>
        <Chip icon="check_circle" color={TD.success} />
        <div style={{flex: 1}}>
          <T size={15.5}>Ready to print</T>
          <U size={13}>30 students · First Term</U>
        </div>
      </div>
      <div style={{height: 10}} />
      <Glow on={downloadGlow} r={999}>
        <Button label="Download whole class" icon="download" />
      </Glow>
      <Label text="Students" />
      <Glow on={rowGlow}>
        <Group>
          {BROAD.slice(0, 5).map(([n], i) => (
            <div key={n} style={{display: 'flex', alignItems: 'center', gap: 14, padding: '12px 16px'}}>
              <Avatar name={n} size={40} i={i} />
              <T size={15.5} style={{flex: 1}}>
                {n}
              </T>
              <Icon name="description" size={22} color={TD.muted} />
            </div>
          ))}
        </Group>
      </Glow>
    </div>
  </div>
);
export const CARD_ROW_Y = (i: number) => 58 + 64 + 12 + 76 + 10 + 56 + 43 + 32 + i * 64;

// ---------------- Lesson note approvals ----------------

export const NOTES: [string, string, string, string][] = [
  ['Mathematics', 'Fractions', 'Mr Femi Ade', 'BASIC 2 · Week 4'],
  ['Basic Science', 'Living and non-living things', 'Mrs Hauwa Musa', 'BASIC 3 · Week 4'],
  ['English Language', 'Nouns and pronouns', 'Mrs Ngozi Eze', 'BASIC 1 · Week 3'],
];
export const NOTE_Y = (i: number) => 58 + 56 + 16 + 44 + i * 96;

export const NotesReview: React.FC<{tab?: number; count?: number; listGlow?: number; quizGlow?: number; quizOn?: boolean; done?: number}> = ({
  tab = 0,
  count = 3,
  listGlow = 0,
  quizGlow = 0,
  quizOn = true,
  done = 0,
}) => (
  <div style={{position: 'absolute', inset: 0, display: 'flex', flexDirection: 'column'}}>
    <Header title="Lesson notes" />
    <div style={{padding: '0 20px'}}>
      <Segmented labels={[`Waiting · ${count}`, 'Approved', 'Returned']} index={tab} />
      <div style={{height: 16}} />
      <Glow on={listGlow}>
        {NOTES.slice(done).map(([s, t, who, cls]) => (
          <div key={t} style={{background: TD.card, borderRadius: TD.rCard, padding: '14px 16px', display: 'flex', alignItems: 'center', gap: 14, marginBottom: 8}}>
            <Chip icon="menu_book" bg={TD.blue} />
            <div style={{flex: 1}}>
              <T size={15}>{`${s} · ${t}`}</T>
              <U size={13}>{who}</U>
              <U size={12}>{cls}</U>
            </div>
            <Tag text="Waiting" tone="warning" />
          </div>
        ))}
      </Glow>
      <Label text="Quiz settings" />
      <Glow on={quizGlow}>
        <Group>
          <div style={{display: 'flex', alignItems: 'center', gap: 14, padding: '12px 16px'}}>
            <Chip icon="auto_awesome" size={40} bg={TD.purple} />
            <div style={{flex: 1}}>
              <T size={15.5}>AI quiz questions</T>
              <U size={12.5}>{quizOn ? 'On. Approved notes get quiz questions for teachers to check.' : 'Off. Switch on to make quiz questions from approved notes.'}</U>
            </div>
            <div style={{width: 52, height: 32, borderRadius: 16, background: quizOn ? TD.ink : TD.line, position: 'relative', flexShrink: 0}}>
              <div style={{position: 'absolute', top: 4, left: quizOn ? 24 : 4, width: 24, height: 24, borderRadius: 12, background: '#fff'}} />
            </div>
          </div>
        </Group>
      </Glow>
    </div>
  </div>
);

export const NoteSheet: React.FC<{appear: number; note?: number; openGlow?: number; pressed?: 'approve' | 'return'; btnGlow?: number}> = ({appear, note = 0, openGlow = 0, pressed, btnGlow = 0}) => (
  <Sheet appear={appear}>
    <H size={20}>{`${NOTES[note][0]} · ${NOTES[note][1]}`}</H>
    <U size={13.5} style={{marginTop: 4}}>
      {`${NOTES[note][2]} · ${NOTES[note][3]}`}
    </U>
    <div style={{height: 14}} />
    <Glow on={openGlow}>
      <Group>
        <div style={{display: 'flex', alignItems: 'center', gap: 14, padding: '12px 16px'}}>
          <Chip icon="picture_as_pdf" size={40} bg={TD.red} color={TD.danger} />
          <T size={15.5} style={{flex: 1}}>
            Open lesson note
          </T>
          <Icon name="chevron_right" size={22} color={TD.muted} />
        </div>
      </Group>
    </Glow>
    <div style={{height: 8}} />
    <Group>
      <div style={{display: 'flex', alignItems: 'center', gap: 14, padding: '12px 16px'}}>
        <Chip icon="quiz" size={40} bg={TD.purple} />
        <T size={15.5} style={{flex: 1}}>
          Quiz questions
        </T>
        <Icon name="chevron_right" size={22} color={TD.muted} />
      </div>
    </Group>
    <div style={{display: 'flex', gap: 10, marginTop: 18}}>
      <Glow on={pressed === 'return' ? btnGlow : 0} r={999} style={{flex: 1}}>
        <div style={{height: 56, borderRadius: 999, background: TD.card, display: 'flex', alignItems: 'center', justifyContent: 'center', gap: 8, transform: `scale(${pressed === 'return' && btnGlow > 0.9 ? 0.96 : 1})`}}>
          <Icon name="reply" size={20} />
          <T size={16} weight={600}>
            Return
          </T>
        </div>
      </Glow>
      <Glow on={pressed === 'approve' ? btnGlow : 0} r={999} style={{flex: 1.3}}>
        <Button label="Approve" icon="check_circle" pressed={pressed === 'approve' && btnGlow > 0.9 ? 1 : 0} />
      </Glow>
    </div>
  </Sheet>
);

export const ReturnSheet: React.FC<{appear: number; note?: number; text: string; caret?: boolean; pressed?: number}> = ({appear, note = 0, text, caret, pressed = 0}) => (
  <Sheet appear={appear}>
    <H size={20}>Return to teacher</H>
    <U size={13.5} style={{marginTop: 4, marginBottom: 14}}>
      {`${NOTES[note][0]} · ${NOTES[note][1]} · ${NOTES[note][2]}`}
    </U>
    <TextBox label="Comment for the teacher" value={text || ''} focused caret={caret} lines={3} />
    {!text && (
      <U size={12.5} style={{margin: '6px 4px 0'}}>
        What should be corrected?
      </U>
    )}
    <div style={{height: 16}} />
    <Button label="Return" icon="reply" pressed={pressed} />
  </Sheet>
);

/** First page of a lesson note PDF. */
export const NotePdf: React.FC = () => (
  <div style={{position: 'absolute', inset: 0, display: 'flex', flexDirection: 'column', background: TD.card}}>
    <Header title="Lesson note" />
    <div style={{flex: 1, padding: '8px 16px 16px', overflow: 'hidden'}}>
      <div style={{background: '#fff', boxShadow: '0 6px 20px rgba(0,0,0,0.12)', padding: 18}}>
        <T size={13} weight={800}>
          LESSON NOTE · MATHEMATICS
        </T>
        <T size={10.5} weight={500} color="#555">
          BASIC 2 · First Term · Week 4 · Mr Femi Ade
        </T>
        <div style={{borderTop: '1px solid #ddd', margin: '10px 0'}} />
        {[
          ['Topic', 'Fractions'],
          ['Objectives', 'Pupils should be able to name halves and quarters, and add simple fractions.'],
          ['Materials', 'Paper circles, a cut orange, flash cards.'],
          ['Introduction', 'Share an orange into equal parts and ask what each part is called.'],
          ['Lesson steps', '1. Show a half and a quarter. 2. Shade parts of circles. 3. Add 1/4 + 1/4.'],
          ['Evaluation', 'What is 1/2 + 1/4? Shade 3/4 of a circle.'],
        ].map(([k, v]) => (
          <div key={k} style={{marginBottom: 8}}>
            <T size={10.5} weight={700}>
              {k}
            </T>
            <T size={10.5} weight={400} color="#333">
              {v}
            </T>
          </div>
        ))}
      </div>
    </div>
  </div>
);

// ---------------- Alerts (2.2.7: in-app only) ----------------

const ALERTS: [string, string, IconName, string][] = [
  ['PTA meeting on Saturday', 'Parents only · 12 Oct', 'family_restroom', TD.blue],
  ['Staff meeting at 2 pm', 'Teachers only · 10 Oct', 'badge', TD.yellow],
  ['Mid-term break', 'General · 8 Oct', 'campaign', TD.mint],
];
/** The round + (New alert) button, top right. */
export const NEW_ALERT_XY: [number, number] = [348, 12 + 22];
/** "Remind parents who owe" button inside the fee collection card. */
export const REMIND_Y = 12 + 44 + 10 + 48 + 8 + 8 + 20 + 104 + 16 + 28;

const Ring: React.FC<{pct: number}> = ({pct}) => {
  const r = 28;
  const c = 2 * Math.PI * r;
  return (
    <div style={{position: 'relative', width: 64, height: 64, flexShrink: 0}}>
      <svg width={64} height={64} style={{position: 'absolute', inset: 0, transform: 'rotate(-90deg)'}}>
        <circle cx={32} cy={32} r={r} fill="none" stroke={TD.card} strokeWidth={6} />
        <circle cx={32} cy={32} r={r} fill="none" stroke={TD.danger} strokeWidth={6} strokeLinecap="round" strokeDasharray={`${(c * pct) / 100} ${c}`} />
      </svg>
      <div style={{position: 'absolute', inset: 0, display: 'flex', alignItems: 'center', justifyContent: 'center'}}>
        <Icon name="warning" size={26} />
      </div>
    </div>
  );
};

export const AlertsScreen: React.FC<{newGlow?: number; remindGlow?: number; remindPressed?: number; fresh?: number}> = ({newGlow = 0, remindGlow = 0, remindPressed = 0, fresh = 0}) => (
  <div style={{position: 'absolute', inset: 0, overflow: 'hidden'}}>
    <div style={{padding: '12px 20px 0'}}>
      <div style={{display: 'flex', alignItems: 'center', height: 44}}>
        <H size={30} style={{flex: 1}}>
          Alerts
        </H>
        <Glow on={newGlow} r={22}>
          <div style={{width: 44, height: 44, borderRadius: 22, background: TD.ink, display: 'flex', alignItems: 'center', justifyContent: 'center'}}>
            <Icon name="add" size={24} color={TD.onInk} />
          </div>
        </Glow>
      </div>
      <div style={{height: 10}} />
      <Segmented labels={['Alerts', 'Social']} index={0} />
      <div style={{height: 16}} />
      <div style={{background: TD.red, borderRadius: 28, padding: 20}}>
        <div style={{display: 'flex', alignItems: 'center', gap: 16}}>
          <Ring pct={42} />
          <div style={{flex: 1}}>
            <T size={12.5} weight={600} style={{opacity: 0.75}}>
              Fee collection · First Term
            </T>
            <H size={20}>Low collection</H>
            <T size={13} weight={400} style={{marginTop: 4, lineHeight: 1.4}}>
              Only 42.0% of fees collected. Aim for 50% or more.
            </T>
          </div>
        </div>
        <div style={{height: 16}} />
        <Glow on={remindGlow} r={999}>
          <Button label="Remind parents who owe" icon="notifications_active" pressed={remindPressed} />
        </Glow>
      </div>
      <div style={{height: 16}} />
      {fresh > 0 && (
        <div style={{opacity: fresh, transform: `translateY(${(1 - fresh) * -10}px)`, background: TD.purple, borderRadius: TD.rCard, padding: '14px 16px', display: 'flex', alignItems: 'center', gap: 14, marginBottom: 8}}>
          <Chip icon="family_restroom" size={40} />
          <div style={{flex: 1}}>
            <T size={15.5}>Resumption date</T>
            <U size={13}>Parents only · Just now</U>
          </div>
          <Tag text="New" tone="purple" />
        </div>
      )}
      {ALERTS.map(([t, s, ic, bg]) => (
        <div key={t} style={{background: TD.card, borderRadius: TD.rCard, padding: '14px 16px', display: 'flex', alignItems: 'center', gap: 14, marginBottom: 8}}>
          <Chip icon={ic} size={40} bg={bg} />
          <div style={{flex: 1}}>
            <T size={15.5}>{t}</T>
            <U size={13}>{s}</U>
          </div>
        </div>
      ))}
    </div>
    <AdminNav index={2} />
  </div>
);

export const AUDIENCES = ['General (everyone in the app)', 'Parents only', 'Teachers only'];

export const NewAlertSheet: React.FC<{appear: number; who: number; whoGlow?: number; title: string; msg: string; focus?: 'who' | 'title' | 'msg'; caret?: boolean; pressed?: number}> = ({
  appear,
  who,
  whoGlow = 0,
  title,
  msg,
  focus,
  caret,
  pressed = 0,
}) => (
  <Sheet appear={appear}>
    <H size={22}>New alert</H>
    <U size={13} style={{marginTop: 6, lineHeight: 1.4}}>
      {'Alerts show only inside the Trideta app. To post on your school website, use Social and switch on "Also post to website".'}
    </U>
    <div style={{height: 16}} />
    <Glow on={whoGlow} r={16}>
      <TextBox label="Who gets it" value={AUDIENCES[who]} trailing="expand_more" focused={focus === 'who'} />
    </Glow>
    <div style={{height: 10}} />
    <TextBox label="Title" value={title} focused={focus === 'title'} caret={caret && focus === 'title'} />
    <div style={{height: 10}} />
    <TextBox label="Message" value={msg} lines={3} focused={focus === 'msg'} caret={caret && focus === 'msg'} />
    <div style={{height: 16}} />
    <Button label="Post alert" icon="send" pressed={pressed} />
  </Sheet>
);

/** Drop-down menu of audiences, opened from "Who gets it". */
export const AudienceMenu: React.FC<{appear: number; top: number; picked?: number}> = ({appear, top, picked}) =>
  appear <= 0 ? null : (
    <div style={{position: 'absolute', left: 36, right: 36, top, opacity: appear, transform: `scaleY(${0.9 + 0.1 * appear})`, transformOrigin: 'top', background: '#fff', borderRadius: 18, boxShadow: '0 10px 30px rgba(0,0,0,0.18)', overflow: 'hidden'}}>
      {AUDIENCES.map((a, i) => (
        <div key={a} style={{padding: '14px 18px', background: picked === i ? TD.mint : 'transparent', display: 'flex', alignItems: 'center'}}>
          <T size={15} style={{flex: 1}}>
            {a}
          </T>
          {picked === i && <Icon name="check_circle" size={20} />}
        </div>
      ))}
    </div>
  );

export {SUBJECTS};
