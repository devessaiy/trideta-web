// Parent app screens, rebuilt from lib/screens/parent/** and lib/screens/family/**
// (light mode, fictional family). Sizes are Flutter logical pixels; y values in
// the *_Y constants are measured from the top of the app area (below the status bar).
import React from 'react';
import {TD, Tone, gradeOf, toneBg, toneFg} from './theme';
import {Avatar, Button, Chip, Group, H, Header, Icon, Label, Pill, Segmented, Sheet, T, Tag, TextBox, U} from './ui';
import {IconName} from './icons';

export const APP_H = 770; // 800 phone minus the 30 px status bar
export const PARENT = 'Grace';
export const SCHOOL = 'Sunrise Model School';

export type Child = {first: string; last: string; cls: string; avg: string; owed: number; bg: string};
export const CHILDREN: Child[] = [
  {first: 'Aisha', last: 'Bello', cls: 'BASIC 2', avg: '72.4%', owed: 0, bg: TD.blue},
  {first: 'Tunde', last: 'Bello', cls: 'JSS 1', avg: '65.0%', owed: 45000, bg: TD.yellow},
];
export const naira = (n: number, dp = 2) => '₦' + n.toLocaleString('en-NG', {minimumFractionDigits: dp, maximumFractionDigits: dp});

const RoundBtn: React.FC<{icon: IconName; size?: number; bg?: string; badge?: string}> = ({icon, size = 44, bg = TD.card, badge}) => (
  <div style={{position: 'relative', width: size, height: size, borderRadius: size / 2, background: bg, display: 'flex', alignItems: 'center', justifyContent: 'center', flexShrink: 0}}>
    <Icon name={icon} size={size * 0.5} />
    {badge && (
      <div style={{position: 'absolute', top: -2, right: -2, minWidth: 18, height: 18, borderRadius: 9, background: TD.danger, display: 'flex', alignItems: 'center', justifyContent: 'center', padding: '0 4px'}}>
        <T size={11} weight={700} color="#fff">
          {badge}
        </T>
      </div>
    )}
  </div>
);

/** Glow ring used to point at a part of the screen. */
export const Glow: React.FC<{on: number; r?: number; children: React.ReactNode; style?: React.CSSProperties}> = ({on, r = TD.rCard, children, style}) => (
  <div style={{borderRadius: r, boxShadow: on > 0 ? `0 0 0 ${2 + on * 3}px rgba(79,91,213,${0.5 * on})` : 'none', ...style}}>{children}</div>
);

// ---------------- bottom navigation (TFloatingNav) ----------------

const NAV: IconName[] = ['home', 'family_restroom', 'notifications', 'person'];
/** Centre of nav item i: x, y. */
export const navXY = (i: number): [number, number] => [58 + 8 + 30 + i * 66, APP_H - 14 - 36];

export const FloatingNav: React.FC<{index: number}> = ({index}) => (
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

// ---------------- Home tab ----------------

const ANNOUNCEMENTS: [string, string, IconName, string, boolean][] = [
  ['PTA meeting on Saturday', '12 October 2026', 'notifications', TD.blue, false],
  ['First term fees', '2 September 2026', 'warning', TD.red, false],
  ['Inter-house sports', '28 August 2026', 'school', TD.mint, false],
];

export const ParentHome: React.FC<{navGlow?: number}> = () => (
  <div style={{position: 'absolute', inset: 0}}>
    <div style={{padding: '12px 20px 0'}}>
      <div style={{display: 'flex', alignItems: 'center', gap: 12}}>
        <Avatar name={PARENT} size={48} i={2} />
        <div style={{flex: 1}}>
          <U size={13}>Welcome back</U>
          <H size={26}>{`Hello, ${PARENT}`}</H>
        </div>
        <RoundBtn icon="switch_account" />
        <div style={{width: 8}} />
        <RoundBtn icon="notifications_none" badge="1" />
      </div>
      <div style={{height: 18}} />
      <div style={{background: TD.mint, borderRadius: TD.rCard, padding: 20}}>
        <div style={{display: 'flex', alignItems: 'center'}}>
          <div style={{flex: 1}}>
            <U size={13}>Current session</U>
            <H size={30} style={{marginTop: 4}}>
              2026/2027
            </H>
          </div>
          <Chip icon="calendar_month" />
        </div>
        <div style={{display: 'flex', gap: 8, marginTop: 14}}>
          {[
            ['Children', '2'],
            ['Alerts', '6'],
            ['Unread', '1'],
          ].map(([l, v]) => (
            <div key={l} style={{flex: 1, background: TD.card, borderRadius: 18, padding: '10px 12px'}}>
              <U size={12}>{l}</U>
              <H size={20} style={{marginTop: 2}}>
                {v}
              </H>
            </div>
          ))}
        </div>
      </div>
      <div style={{height: 14}} />
      <div style={{background: TD.yellow, borderRadius: TD.rCard, padding: '14px 16px', display: 'flex', alignItems: 'center', gap: 12}}>
        <Chip icon="campaign" size={46} />
        <div style={{flex: 1}}>
          <div style={{display: 'flex', alignItems: 'center', gap: 6}}>
            <T size={12} weight={600}>
              Latest announcement
            </T>
            <div style={{width: 7, height: 7, borderRadius: 4, background: TD.danger}} />
          </div>
          <T size={15.5} style={{marginTop: 3}}>
            Mid-term break
          </T>
          <T size={13} weight={400} style={{marginTop: 2}}>
            School closes on Friday 23 October and opens again on Monday 2 November.
          </T>
        </div>
        <Icon name="chevron_right" size={22} />
      </div>
      <div style={{display: 'flex', alignItems: 'center'}}>
        <div style={{flex: 1}}>
          <Label text="Earlier announcements" />
        </div>
        <Pill small text="See all" />
      </div>
      <Group>
        {ANNOUNCEMENTS.map(([t, d, ic, bg]) => (
          <div key={t} style={{display: 'flex', alignItems: 'center', gap: 14, padding: '12px 16px'}}>
            <Chip icon={ic} size={40} bg={bg} />
            <div style={{flex: 1}}>
              <T size={15}>{t}</T>
              <U size={12.5}>{d}</U>
            </div>
            <Icon name="check_circle" size={20} color={TD.success} />
          </div>
        ))}
      </Group>
    </div>
    <FloatingNav index={0} />
  </div>
);

// ---------------- Wards tab ----------------

/** Top of ward card i and the centre of its support button. */
export const WARD_TOP = (i: number) => 86 + i * 238;
export const WARD_SUPPORT = (i: number): [number, number] => [334, WARD_TOP(i) + 188];

export const WardCard: React.FC<{c: Child; glow?: number; statGlow?: number}> = ({c, glow = 0, statGlow = 0}) => (
  <Glow on={glow} style={{marginBottom: 14}}>
    <div style={{background: c.bg, borderRadius: TD.rCard, padding: 18}}>
      <div style={{display: 'flex', alignItems: 'center', gap: 14}}>
        <div style={{width: 60, height: 60, borderRadius: 30, background: TD.chip, display: 'flex', alignItems: 'center', justifyContent: 'center'}}>
          <H size={24}>{c.first[0]}</H>
        </div>
        <div style={{flex: 1}}>
          <H size={18}>{`${c.first} ${c.last}`}</H>
          <div style={{marginTop: 6}}>
            <Pill small text={c.cls} bg={TD.chip} />
          </div>
        </div>
        <Icon name="chevron_right" size={22} color={TD.muted} />
      </div>
      <Glow on={statGlow} r={18} style={{marginTop: 14}}>
        <div style={{display: 'flex', gap: 10}}>
          {[
            ['Average', c.avg, TD.ink],
            ['Outstanding', naira(c.owed, 0), c.owed > 0 ? TD.danger : TD.success],
          ].map(([l, v, col]) => (
            <div key={l} style={{flex: 1, background: TD.chip, borderRadius: 18, padding: '12px 14px'}}>
              <U size={12.5}>{l}</U>
              <H size={19} color={col} style={{marginTop: 2}}>
                {v}
              </H>
            </div>
          ))}
        </div>
      </Glow>
      <div style={{display: 'flex', alignItems: 'center', gap: 6, marginTop: 12}}>
        <Icon name="school" size={16} color={TD.muted} />
        <U size={12.5} style={{flex: 1}}>
          {SCHOOL}
        </U>
        <RoundBtn icon="support_agent" size={36} bg={TD.chip} />
      </div>
    </div>
  </Glow>
);

export const WardsScreen: React.FC<{glows?: number[]; statGlow?: number; children?: React.ReactNode}> = ({glows = [], statGlow = 0, children}) => (
  <div style={{position: 'absolute', inset: 0}}>
    <div style={{padding: '12px 20px 0'}}>
      <H size={30}>My children</H>
      <U size={13.5} style={{marginTop: 4}}>
        Results, fees and attendance
      </U>
      <div style={{height: 16}} />
      {CHILDREN.map((c, i) => (
        <WardCard key={c.first} c={c} glow={glows[i]} statGlow={i === 0 ? statGlow : 0} />
      ))}
    </div>
    <FloatingNav index={1} />
    {children}
  </div>
);

// ---------------- One child's records ----------------

export const REC_TAB_Y = 227;
export const REC_TAB_X = [110, 280];
export const REC_CONTENT = 272;

export const SUBJECTS: [string, number][] = [
  ['Mathematics', 78],
  ['English Language', 71],
  ['Basic Science', 66],
  ['Social Studies', 58],
  ['Civic Education', 81],
];
const gradeColor = (g: string) => (g === 'A' ? TD.success : g === 'B' ? TD.info : g === 'C' ? TD.warning : g === 'F' ? TD.danger : TD.muted);
const tint = (hex: string, a: number) => {
  const n = parseInt(hex.slice(1), 16);
  return `rgba(${n >> 16},${(n >> 8) & 255},${n & 255},${a})`;
};

const StatCard: React.FC<{title: string; main: string; sub?: string; icon: IconName; bg: string}> = ({title, main, sub, icon, bg}) => (
  <div style={{flex: 1, background: bg, borderRadius: TD.rCard, padding: 18}}>
    <Chip icon={icon} size={42} />
    <U size={13} style={{marginTop: 14}}>
      {title}
    </U>
    <H size={28} style={{marginTop: 4}}>
      {main}
    </H>
    {sub && <U size={12}>{sub}</U>}
  </div>
);

export type RecordsProps = {
  child?: Child;
  tab: number;
  scroll?: number;
  statsGlow?: number;
  gradesGlow?: number;
  reportGlow?: number;
  locked?: boolean;
  receiptsGlow?: number;
  balanceGlow?: number;
  lockGlow?: number;
  owedOverride?: number;
};

const Card: React.FC<{bg: string; icon: IconName; iconColor?: string; title: string; titleColor?: string; subtitle: string; trailing?: React.ReactNode}> = ({
  bg,
  icon,
  iconColor = TD.ink,
  title,
  titleColor = TD.ink,
  subtitle,
  trailing,
}) => (
  <div style={{background: bg, borderRadius: TD.rCard, padding: '14px 16px', display: 'flex', alignItems: 'center', gap: 14, marginBottom: 8}}>
    <Chip icon={icon} color={iconColor} />
    <div style={{flex: 1}}>
      <T size={15.5} color={titleColor}>
        {title}
      </T>
      <U size={13} style={{marginTop: 2}}>
        {subtitle}
      </U>
    </div>
    {trailing}
  </div>
);

export const PAYMENTS: [string, string, number][] = [
  ['School fees', 'Sep 4, 2026', 60000],
  ['Uniform and books', 'Sep 4, 2026', 18500],
  ['School fees', 'May 6, 2026', 55000],
];

export const RecordsScreen: React.FC<RecordsProps> = ({
  child = CHILDREN[0],
  tab,
  scroll = 0,
  statsGlow = 0,
  gradesGlow = 0,
  reportGlow = 0,
  locked,
  receiptsGlow = 0,
  balanceGlow = 0,
  lockGlow = 0,
  owedOverride,
}) => {
  const owed = owedOverride ?? child.owed;
  return (
    <div style={{position: 'absolute', inset: 0, display: 'flex', flexDirection: 'column'}}>
      <Header title={`${child.first}'s records`} />
      <div style={{padding: '16px 20px 0'}}>
        <div style={{background: TD.mint, borderRadius: TD.rCard, padding: 20, display: 'flex', alignItems: 'center', gap: 18}}>
          <div style={{width: 76, height: 76, borderRadius: 38, background: TD.chip, display: 'flex', alignItems: 'center', justifyContent: 'center'}}>
            <H size={30}>{child.first[0]}</H>
          </div>
          <div style={{flex: 1}}>
            <H size={22}>{`${child.first} ${child.last}`}</H>
            <div style={{marginTop: 10}}>
              <Pill small text={child.cls} bg={TD.chip} />
            </div>
            <U size={13} style={{marginTop: 8}}>
              Session: 2026/2027
            </U>
          </div>
        </div>
        <div style={{height: 16}} />
        <Segmented labels={['Academics', 'Finances']} index={tab} />
      </div>
      <div style={{flex: 1, overflow: 'hidden'}}>
        <div style={{padding: '18px 20px 0', transform: `translateY(${-scroll}px)`}}>
          {tab === 0 ? (
            <>
              <Glow on={statsGlow}>
                <div style={{display: 'flex', gap: 12}}>
                  <StatCard title="Attendance" main="92.5%" sub="37/40 Days" icon="calendar_month" bg={TD.blue} />
                  <StatCard title="Average" main={locked ? '—' : '72.4'} icon="trending_up" bg={TD.purple} />
                </div>
              </Glow>
              <div style={{height: 8}} />
              <Label text="Subject grades" />
              {locked ? (
                <Glow on={lockGlow} style={{marginBottom: 8}}>
                  <Card
                    bg={TD.red}
                    icon="lock"
                    iconColor={TD.danger}
                    title="Results are hidden"
                    titleColor={TD.danger}
                    subtitle={`They appear as soon as the school records payment of the outstanding ${naira(owed, 0)}.`}
                  />
                </Glow>
              ) : (
                <Glow on={gradesGlow}>
                  <div style={{background: TD.card, borderRadius: TD.rCard}}>
                    {SUBJECTS.map(([s, score], i) => {
                      const g = gradeOf(score);
                      const c = gradeColor(g);
                      return (
                        <div key={s} style={{borderTop: i > 0 ? `1px solid ${TD.line}` : 'none', margin: i > 0 ? '0 20px' : 0}}>
                          <div style={{padding: i > 0 ? '16px 0' : '16px 20px'}}>
                            <div style={{display: 'flex', alignItems: 'center', gap: 12}}>
                              <H size={14} style={{flex: 1, letterSpacing: 0.2}}>
                                {s.toUpperCase()}
                              </H>
                              <div style={{padding: '6px 12px', borderRadius: 14, background: tint(c, 0.12)}}>
                                <T size={12.5} weight={700} color={c}>{`${score} (${g})`}</T>
                              </div>
                            </div>
                            <div style={{height: 6, borderRadius: 10, background: tint(c, 0.14), marginTop: 12, overflow: 'hidden'}}>
                              <div style={{width: `${score}%`, height: '100%', background: c, borderRadius: 10}} />
                            </div>
                          </div>
                        </div>
                      );
                    })}
                  </div>
                </Glow>
              )}
              <Label text="Report sheets and records" />
              {!locked && (
                <Glow on={reportGlow} style={{marginBottom: 8}}>
                  <Card bg={TD.blue} icon="description" title="1st Term · 2026/2027" subtitle={`Report sheet · ${child.cls}`} trailing={<Icon name="chevron_right" size={22} color={TD.muted} />} />
                </Glow>
              )}
              {locked ? (
                <Card
                  bg={TD.red}
                  icon="lock"
                  iconColor={TD.danger}
                  title="Full academic dossier"
                  titleColor={TD.danger}
                  subtitle="Locked due to outstanding fees."
                  trailing={<Icon name="lock" size={22} color={TD.danger} />}
                />
              ) : (
                <Card bg={TD.mint} icon="picture_as_pdf" title="Full academic dossier" subtitle="Download the complete report history." trailing={<Icon name="download" size={22} />} />
              )}
            </>
          ) : (
            <>
              <Glow on={balanceGlow}>
                <div style={{background: owed > 0 ? TD.red : TD.mint, borderRadius: TD.rCard, padding: 22}}>
                  <div style={{display: 'flex', alignItems: 'center', gap: 12}}>
                    <Chip icon={owed > 0 ? 'account_balance_wallet' : 'verified'} size={44} color={owed > 0 ? TD.danger : TD.success} />
                    <T size={12} weight={600} color={owed > 0 ? TD.danger : TD.success} style={{letterSpacing: 1}}>
                      CURRENT OUTSTANDING
                    </T>
                  </div>
                  <H size={38} color={owed > 0 ? TD.danger : TD.success} style={{marginTop: 18, fontWeight: 700}}>
                    {naira(owed)}
                  </H>
                  {owed > 0 && (
                    <U size={12.5} style={{marginTop: 8, color: TD.danger}}>
                      {`Past terms ${naira(15000)} + this term ${naira(30000)}`}
                    </U>
                  )}
                </div>
              </Glow>
              <div style={{height: 8}} />
              <Label text="Payment history" />
              <Glow on={receiptsGlow}>
                {PAYMENTS.map(([cat, date, amt]) => (
                  <Card
                    key={cat + date}
                    bg={TD.mint}
                    icon="receipt_long"
                    iconColor={TD.success}
                    title={cat}
                    subtitle={date}
                    trailing={
                      <div style={{display: 'flex', alignItems: 'center', gap: 2}}>
                        <H size={15} color={TD.success} style={{fontWeight: 700}}>
                          {naira(amt)}
                        </H>
                        <Icon name="chevron_right" size={22} color={TD.muted} />
                      </div>
                    }
                  />
                ))}
              </Glow>
            </>
          )}
        </div>
      </div>
    </div>
  );
};

// ---------------- Receipt ----------------

const BRAND = '#1D4ED8'; // the (fictional) school's brand colour: receipts may use it

const TicketRow: React.FC<{l: string; v: string; bold?: boolean; color?: string}> = ({l, v, bold, color = '#000'}) => (
  <div style={{display: 'flex', justifyContent: 'space-between', margin: '5px 0'}}>
    <T size={10.5} weight={500} color="#757575">
      {l}
    </T>
    <T size={bold ? 13 : 11.5} weight={bold ? 800 : 600} color={color}>
      {v}
    </T>
  </div>
);
const Dashes = () => <div style={{borderTop: '1.5px dashed rgba(0,0,0,0.14)', margin: '12px 0'}} />;

export const ReceiptScreen: React.FC<{pressed?: 'image' | 'pdf'}> = ({pressed}) => (
  <div style={{position: 'absolute', inset: 0, display: 'flex', flexDirection: 'column', background: TD.bg}}>
    <div style={{height: 44, display: 'flex', alignItems: 'center', margin: '8px 20px 6px'}}>
      <RoundBtn icon="arrow_back" />
      <H size={18} style={{flex: 1, textAlign: 'center'}}>
        Receipt
      </H>
      <Tag text="Paid" tone="success" icon="check_circle" />
    </div>
    <div style={{flex: 1, overflow: 'hidden', padding: '8px 20px 0'}}>
      <div style={{background: TD.card, borderRadius: 32, padding: 14}}>
        <div style={{background: '#fff', borderRadius: 4, overflow: 'hidden'}}>
          <div style={{height: 6, background: BRAND}} />
          <div style={{padding: '18px 22px 16px', textAlign: 'center'}}>
            <Icon name="account_balance" size={40} color="#BDBDBD" style={{margin: '0 auto'}} />
            <T size={14} weight={900} color="#000" style={{marginTop: 10, letterSpacing: 0.5}}>
              SUNRISE MODEL SCHOOL
            </T>
            <T size={9.5} weight={400} color="#757575">
              12 Unity Road, Ibadan
            </T>
            <Dashes />
            <T size={12} weight={700} color="#000" style={{letterSpacing: 1}}>
              OFFICIAL PAYMENT RECEIPT
            </T>
            <Dashes />
            <TicketRow l="DATE" v="Sep 4, 2026" />
            <TicketRow l="RECEIPT NO" v="SMS-2026-0417" />
            <TicketRow l="STUDENT" v="AISHA BELLO" />
            <TicketRow l="PAYMENT FOR" v="School fees" />
            <TicketRow l="METHOD" v="Bank transfer" />
            <Dashes />
            <TicketRow l="PREVIOUS BALANCE" v={naira(60000)} />
            <TicketRow l="TOTAL AMOUNT PAID" v={naira(60000)} bold color="#2E7D32" />
            <div style={{borderTop: '1px solid rgba(0,0,0,0.26)', margin: '10px 0'}} />
            <TicketRow l="CURRENT OUTSTANDING" v={naira(0)} bold />
            <T size={12} weight={700} color="#000" style={{marginTop: 14}}>
              Thank you for your payment!
            </T>
            <T size={9} weight={400} color="#9E9E9E" style={{marginTop: 4}}>
              Digital Receipt by TriDeta
            </T>
          </div>
        </div>
      </div>
    </div>
    <div style={{display: 'flex', gap: 10, padding: '10px 20px 16px'}}>
      <div style={{flex: 1, transform: `scale(${pressed === 'image' ? 0.96 : 1})`}}>
        <div style={{height: 56, borderRadius: 999, background: TD.card, display: 'flex', alignItems: 'center', justifyContent: 'center', gap: 8}}>
          <Icon name="image" size={20} />
          <T size={16} weight={600}>
            Image
          </T>
        </div>
      </div>
      <div style={{flex: 1}}>
        <Button label="PDF" icon="picture_as_pdf" pressed={pressed === 'pdf' ? 1 : 0} />
      </div>
    </div>
  </div>
);

/** "Contact the school" sheet from the Wards tab support button. */
export const ContactSheet: React.FC<{appear: number}> = ({appear}) => (
  <Sheet appear={appear}>
    <H size={20}>Contact the school</H>
    <U size={13.5} style={{marginTop: 4, marginBottom: 14}}>
      {SCHOOL}
    </U>
    <Group>
      {(
        [
          ['call', 'Call', '0803 000 0000'],
          ['email', 'Email', 'office@sunrise.example'],
        ] as [IconName, string, string][]
      ).map(([ic, t, s]) => (
        <div key={t} style={{display: 'flex', alignItems: 'center', gap: 14, padding: '12px 16px'}}>
          <Chip icon={ic} size={40} />
          <div style={{flex: 1}}>
            <T size={15.5}>{t}</T>
            <U size={13}>{s}</U>
          </div>
          <Icon name="chevron_right" size={22} color={TD.muted} />
        </div>
      ))}
    </Group>
  </Sheet>
);

// ---------------- Family profiles ----------------

export type Profile = {name: string; parent?: boolean; bg: string; note?: string; locked?: boolean};
export const PROFILES: Profile[] = [
  {name: 'Parent', parent: true, bg: TD.blue},
  {name: 'Aisha', bg: TD.yellow},
  {name: 'Tunde', bg: TD.mint},
];
/** Centre of profile tile i (2 per row, the third centred below). */
export const TILE_XY = (i: number): [number, number] => (i < 2 ? [126 + i * 138, 153] : [195, 324]);

const ProfileTile: React.FC<{p: Profile; glow?: number}> = ({p, glow = 0}) => (
  <div style={{width: 120, display: 'flex', flexDirection: 'column', alignItems: 'center'}}>
    <div style={{position: 'relative'}}>
      <Glow on={glow} r={28}>
        <div style={{width: 104, height: 104, borderRadius: 28, background: p.bg, display: 'flex', alignItems: 'center', justifyContent: 'center'}}>
          {p.parent ? <Icon name="family_restroom" size={46} /> : <Avatar name={p.name} size={76} i={0} />}
        </div>
      </Glow>
      <div style={{position: 'absolute', right: -4, bottom: -4, padding: 6, borderRadius: 20, background: TD.bg}}>
        <Icon name={p.note === 'Set a PIN' ? 'lock_open' : 'lock'} size={16} />
      </div>
    </div>
    <H size={16} style={{marginTop: 10}}>
      {p.name}
    </H>
    {p.note && <U size={12}>{p.note}</U>}
  </div>
);

export const ProfilesScreen: React.FC<{profiles?: Profile[]; glows?: number[]}> = ({profiles = PROFILES, glows = []}) => (
  <div style={{position: 'absolute', inset: 0, padding: '40px 24px 0'}}>
    <H size={26} style={{textAlign: 'center'}}>
      {"Who's using Trideta?"}
    </H>
    <div style={{display: 'flex', flexWrap: 'wrap', justifyContent: 'center', columnGap: 18, rowGap: 22, marginTop: 30, padding: '0 18px'}}>
      {profiles.map((p, i) => (
        <ProfileTile key={p.name} p={p} glow={glows[i]} />
      ))}
    </div>
    <div style={{display: 'flex', justifyContent: 'center', marginTop: 36}}>
      <Pill text="Change a PIN" icon="edit" />
    </div>
    <T size={14.5} weight={600} color={TD.info} style={{textAlign: 'center', marginTop: 18}}>
      Log out
    </T>
  </div>
);

/** PinPad in a bottom sheet. Key centres: see pinKeyXY. */
export const PIN_TOP = 214;
export const pinKeyXY = (k: string): [number, number] => {
  const order = ['1', '2', '3', '4', '5', '6', '7', '8', '9', '', '0', '<'];
  const i = order.indexOf(k);
  return [111 + (i % 3) * 84, PIN_TOP + 186 + Math.floor(i / 3) * 84];
};

export const PinSheet: React.FC<{appear: number; title: string; subtitle?: string; filled: number; pressed?: string; error?: string; below?: string; belowGlow?: number}> = ({
  appear,
  title,
  subtitle,
  filled,
  pressed,
  error,
  below,
  belowGlow = 0,
}) => (
  <div style={{position: 'absolute', inset: 0, background: `rgba(0,0,0,${0.4 * appear})`}}>
    <div
      style={{
        position: 'absolute',
        left: 0,
        right: 0,
        top: PIN_TOP,
        bottom: 0,
        background: TD.bg,
        borderRadius: '28px 28px 0 0',
        padding: '12px 20px 0',
        transform: `translateY(${(1 - appear) * 100}%)`,
        display: 'flex',
        flexDirection: 'column',
        alignItems: 'center',
      }}
    >
      <div style={{width: 40, height: 4, borderRadius: 2, background: TD.line, marginBottom: 16}} />
      <H size={20} style={{textAlign: 'center'}}>
        {title}
      </H>
      <U size={13.5} style={{marginTop: 4, textAlign: 'center', minHeight: 18}}>
        {subtitle ?? ''}
      </U>
      <div style={{height: 18}} />
      <div style={{display: 'flex', gap: 14, height: 24, alignItems: 'center'}}>
        {[0, 1, 2, 3].map((i) => (
          <div key={i} style={{width: 16, height: 16, borderRadius: 8, border: `2px solid ${error ? TD.danger : TD.ink}`, background: i < filled ? TD.ink : 'transparent'}} />
        ))}
      </div>
      <div style={{height: 36, display: 'flex', alignItems: 'center'}}>
        <T size={13.5} weight={600} color={TD.danger}>
          {error ?? ''}
        </T>
      </div>
      {[
        ['1', '2', '3'],
        ['4', '5', '6'],
        ['7', '8', '9'],
        ['', '0', '<'],
      ].map((row, r) => (
        <div key={r} style={{display: 'flex'}}>
          {row.map((k) => (
            <div key={k + r} style={{width: 84, height: 84, display: 'flex', alignItems: 'center', justifyContent: 'center'}}>
              {k && (
                <div
                  style={{
                    width: 72,
                    height: 72,
                    borderRadius: 36,
                    background: k === '<' ? 'transparent' : pressed === k ? TD.line : TD.card,
                    display: 'flex',
                    alignItems: 'center',
                    justifyContent: 'center',
                    transform: `scale(${pressed === k ? 0.92 : 1})`,
                  }}
                >
                  {k === '<' ? <Icon name="backspace" size={24} /> : <H size={26}>{k}</H>}
                </div>
              )}
            </div>
          ))}
        </div>
      ))}
      {below && (
        <Glow on={belowGlow} r={12} style={{marginTop: 4, padding: '6px 10px'}}>
          <T size={14.5} weight={600} color={TD.info}>
            {below}
          </T>
        </Glow>
      )}
    </div>
  </div>
);

/** Security-question step of the PIN setup sheet. */
export const QuestionSheet: React.FC<{q: string; a: string; focus?: 'q' | 'a'; caret?: boolean; pressed?: number}> = ({q, a, focus, caret, pressed = 0}) => (
  <Sheet appear={1}>
    <H size={20}>Security question</H>
    <U size={13.5} style={{marginTop: 4, lineHeight: 1.45}}>
      If the PIN is ever forgotten, answering this question lets you make a new one.
    </U>
    <div style={{height: 16}} />
    <TextBox label="Your question" value={q} focused={focus === 'q'} caret={caret && focus === 'q'} />
    <div style={{height: 12}} />
    <TextBox label="Answer" value={a} focused={focus === 'a'} caret={caret && focus === 'a'} />
    <div style={{height: 20}} />
    <Button label="Save PIN" icon="lock" pressed={pressed} />
  </Sheet>
);

// ---------------- Child profile + quizzes ----------------

export const ChildHome: React.FC<{quizGlow?: number}> = ({quizGlow = 0}) => (
  <div style={{position: 'absolute', inset: 0, padding: '12px 20px 0'}}>
    <div style={{display: 'flex', alignItems: 'center', gap: 12}}>
      <Avatar name="Aisha" size={56} i={3} />
      <div style={{flex: 1}}>
        <H size={26}>Hi Aisha!</H>
        <U size={13}>Welcome back</U>
      </div>
      <Pill small text="Switch" icon="switch_account" />
    </div>
    <Label text="My schools" />
    <Group>
      <div style={{display: 'flex', alignItems: 'center', gap: 14, padding: '12px 16px'}}>
        <Avatar name="S" size={40} i={0} />
        <div style={{flex: 1}}>
          <T size={15.5}>{SCHOOL}</T>
          <U size={13}>BASIC 2</U>
        </div>
      </div>
    </Group>
    <Label text="Practice" />
    <Glow on={quizGlow}>
      <div style={{background: TD.purple, borderRadius: TD.rCard, padding: '14px 16px', display: 'flex', alignItems: 'center', gap: 14}}>
        <Chip icon="quiz" />
        <div style={{flex: 1}}>
          <T size={15.5}>Practice quizzes</T>
          <U size={13} style={{marginTop: 2}}>
            {"Practise this week's lessons"}
          </U>
        </div>
      </div>
    </Glow>
  </div>
);
/** Centre y of the Practice quizzes card on ChildHome. */
export const CHILD_QUIZ_Y = 12 + 56 + 43 + 64 + 8 + 43 + 38;

export type QuizInfo = {subject: string; topic: string; week: number; count: number; best?: [number, number]; tries?: number};
export const QUIZZES: QuizInfo[] = [
  {subject: 'Mathematics', topic: 'Fractions', week: 4, count: 5},
  {subject: 'English Language', topic: 'Nouns and pronouns', week: 3, count: 5, best: [4, 5], tries: 2},
  {subject: 'Basic Science', topic: 'Living and non-living things', week: 3, count: 5, best: [2, 5], tries: 1},
];
const scoreTone = (p?: number): Tone => (p === undefined ? 'purple' : p >= 0.7 ? 'success' : p >= 0.5 ? 'warning' : 'danger');

export const QuizHub: React.FC<{listGlow?: number; newGlow?: number}> = ({listGlow = 0, newGlow = 0}) => (
  <div style={{position: 'absolute', inset: 0, display: 'flex', flexDirection: 'column'}}>
    <Header title="Practice quizzes" />
    <div style={{padding: '8px 20px 0'}}>
      <div style={{display: 'flex', alignItems: 'center', gap: 12}}>
        <Avatar name="Aisha" size={48} i={3} />
        <div style={{flex: 1}}>
          <H size={22}>Hi Aisha</H>
          <U size={13}>BASIC 2 · Sunrise Model School</U>
        </div>
      </div>
      <Label text="Quizzes" />
      <Glow on={listGlow}>
        {QUIZZES.map((q) => {
          const pct = q.best ? q.best[0] / q.best[1] : undefined;
          const tone = scoreTone(pct);
          return (
            <div key={q.topic} style={{background: TD.card, borderRadius: TD.rCard, padding: '14px 16px', display: 'flex', alignItems: 'center', gap: 12, marginBottom: 8}}>
              <Chip icon="menu_book" bg={toneBg(tone)} />
              <div style={{flex: 1}}>
                <T size={15}>{q.subject}</T>
                <T size={13.5} weight={400}>
                  {q.topic}
                </T>
                <U size={12} style={{marginTop: 3}}>{`Week ${q.week} · 1st Term · ${q.count} questions`}</U>
              </div>
              {q.best ? (
                <div style={{display: 'flex', flexDirection: 'column', alignItems: 'flex-end', gap: 4}}>
                  <Tag text={`Best ${q.best[0]}/${q.best[1]}`} tone={tone} />
                  <U size={11.5}>{`${q.tries} ${q.tries === 1 ? 'try' : 'tries'}`}</U>
                </div>
              ) : (
                <Glow on={newGlow} r={12}>
                  <Tag text="New" tone="purple" />
                </Glow>
              )}
            </div>
          );
        })}
      </Glow>
    </div>
  </div>
);
export const QUIZ_ROW_Y = (i: number) => 58 + 8 + 48 + 43 + 50 + i * 108;

export const QUESTIONS: {q: string; options: string[]; correct: number}[] = [
  {q: 'What is 1/2 + 1/4?', options: ['3/4', '2/6', '1/6', '2/4'], correct: 0},
  {q: 'Which fraction is the biggest?', options: ['1/8', '1/3', '1/2', '1/5'], correct: 2},
];

export const QuizTake: React.FC<{index: number; total: number; selected?: number; pressedNext?: number; last?: boolean}> = ({index, total, selected, pressedNext = 0, last}) => {
  const q = QUESTIONS[index === 0 ? 0 : 1];
  return (
    <div style={{position: 'absolute', inset: 0, display: 'flex', flexDirection: 'column'}}>
      <Header title="Mathematics" />
      <div style={{padding: '0 20px'}}>
        <div style={{height: 8, borderRadius: 6, background: TD.card, overflow: 'hidden'}}>
          <div style={{width: `${((index + 1) / total) * 100}%`, height: '100%', background: TD.ink}} />
        </div>
      </div>
      <div style={{flex: 1, padding: 20}}>
        <U size={13}>{`Question ${index + 1} of ${total}`}</U>
        <div style={{background: TD.purple, borderRadius: 28, padding: 20, marginTop: 8}}>
          <T size={18} weight={700} style={{lineHeight: 1.4}}>
            {q.q}
          </T>
        </div>
        <div style={{height: 16}} />
        {q.options.map((o, i) => (
          <div key={o} style={{background: selected === i ? TD.mint : TD.card, borderRadius: 22, padding: '12px 14px', display: 'flex', alignItems: 'center', gap: 12, marginBottom: 10}}>
            <div style={{width: 36, height: 36, borderRadius: TD.rChip, background: selected === i ? TD.ink : TD.chip, display: 'flex', alignItems: 'center', justifyContent: 'center'}}>
              <H size={16} color={selected === i ? TD.onInk : TD.ink}>
                {'ABCD'[i]}
              </H>
            </div>
            <T size={15} weight={selected === i ? 700 : 500} style={{flex: 1}}>
              {o}
            </T>
            {selected === i && <Icon name="check_circle" size={24} />}
          </div>
        ))}
      </div>
      <div style={{display: 'flex', gap: 10, padding: '4px 20px 14px'}}>
        {index > 0 && (
          <div style={{flex: 1, height: 56, borderRadius: 999, background: TD.card, display: 'flex', alignItems: 'center', justifyContent: 'center'}}>
            <T size={16} weight={600}>
              Back
            </T>
          </div>
        )}
        <div style={{flex: 2}}>
          <Button label={last ? 'Finish' : 'Next'} icon={last ? 'flag' : 'arrow_forward'} pressed={pressedNext} />
        </div>
      </div>
    </div>
  );
};
/** Centre y of answer option i, and of the Next button. */
export const OPTION_Y = (i: number) => 221 + i * 70;
export const NEXT_Y = APP_H - 14 - 28;

export const QuizResult: React.FC<{glowAnswers?: number}> = ({glowAnswers = 0}) => (
  <div style={{position: 'absolute', inset: 0, display: 'flex', flexDirection: 'column'}}>
    <Header title="Mathematics" />
    <div style={{padding: '8px 20px 0'}}>
      <div style={{background: TD.mint, borderRadius: TD.rCard, padding: 20, display: 'flex', alignItems: 'center', gap: 12}}>
        <div style={{flex: 1}}>
          <U size={13}>Well done, Aisha!</U>
          <H size={30} style={{marginTop: 4}}>
            4 / 5
          </H>
          <U size={13} style={{marginTop: 2}}>
            80% correct
          </U>
        </div>
        <Chip icon="emoji_events" size={48} />
      </div>
      <div style={{display: 'flex', gap: 10, marginTop: 12}}>
        <div style={{flex: 1, height: 56, borderRadius: 999, background: TD.card, display: 'flex', alignItems: 'center', justifyContent: 'center'}}>
          <T size={16} weight={600}>
            Done
          </T>
        </div>
        <div style={{flex: 1}}>
          <Button label="Try again" icon="refresh" />
        </div>
      </div>
      <Label text="Answers" />
      <Glow on={glowAnswers}>
        {[
          ['1. What is 1/2 + 1/4?', '3/4', '3/4', true],
          ['2. Which fraction is the biggest?', '1/3', '1/2', false],
          ['3. What is 3/4 - 1/4?', '1/2', '1/2', true],
        ].map(([q, yours, right, ok]) => (
          <div key={q as string} style={{background: ok ? TD.mint : TD.red, borderRadius: TD.rCard, padding: '14px 16px', marginBottom: 8}}>
            <T size={14.5} weight={600}>
              {q as string}
            </T>
            <U size={13} style={{marginTop: 4}}>{`Your answer: ${yours}`}</U>
            {!ok && <T size={13} weight={600} color={TD.success}>{`Correct answer: ${right}`}</T>}
          </div>
        ))}
      </Glow>
    </div>
  </div>
);

/** Profile tab with the Quiz star posts row, and the consent screen. */
export const ParentProfile: React.FC<{rowGlow?: number}> = ({rowGlow = 0}) => (
  <div style={{position: 'absolute', inset: 0}}>
    <div style={{padding: '12px 20px 0'}}>
      <H size={30}>Profile</H>
      <div style={{display: 'flex', alignItems: 'center', gap: 14, marginTop: 16, background: TD.card, borderRadius: TD.rCard, padding: 18}}>
        <Avatar name={PARENT} size={64} i={2} />
        <div>
          <H size={20}>Grace Bello</H>
          <T size={13.5} weight={400}>
            grace.bello@example.com
          </T>
          <div style={{marginTop: 6}}>
            <Tag text="Parent" tone="success" icon="family_restroom" />
          </div>
        </div>
      </div>
      <Label text="Appearance" />
      <Segmented labels={['Light', 'System', 'Dark']} index={1} />
      <Label text="Profiles" />
      <Group>
        <div style={{display: 'flex', alignItems: 'center', gap: 14, padding: '12px 16px'}}>
          <Chip icon="switch_account" size={40} />
          <div style={{flex: 1}}>
            <T size={15.5}>Switch profile</T>
            <U size={13}>Change PINs from the profiles screen</U>
          </div>
          <Icon name="chevron_right" size={22} color={TD.muted} />
        </div>
      </Group>
      <Label text="Privacy" />
      <Glow on={rowGlow}>
        <Group>
          <div style={{display: 'flex', alignItems: 'center', gap: 14, padding: '12px 16px'}}>
            <Chip icon="emoji_events" size={40} />
            <div style={{flex: 1}}>
              <T size={15.5}>Quiz star posts</T>
              <U size={13}>Allow the school to name your child as a weekly quiz star</U>
            </div>
            <Icon name="chevron_right" size={22} color={TD.muted} />
          </div>
        </Group>
      </Glow>
    </div>
    <FloatingNav index={3} />
  </div>
);

export const ConsentScreen: React.FC<{on: boolean[]; glow?: number}> = ({on, glow = 0}) => (
  <div style={{position: 'absolute', inset: 0, display: 'flex', flexDirection: 'column'}}>
    <Header title="Quiz star posts" />
    <div style={{padding: '8px 20px 0'}}>
      <div style={{background: TD.blue, borderRadius: 22, padding: '14px 16px 14px 14px', display: 'flex', gap: 12, marginBottom: 14}}>
        <Chip icon="emoji_events" size={36} color={TD.info} />
        <T size={13.5} weight={400} style={{flex: 1, lineHeight: 1.4}}>
          Each week a school can celebrate its top quiz children in a post. A child is only named if you allow it. Only the first name, last initial and class are shown, never a
          photo.
        </T>
      </div>
      <Glow on={glow}>
        <Group>
          {CHILDREN.map((c, i) => (
            <div key={c.first} style={{display: 'flex', alignItems: 'center', gap: 14, padding: '12px 16px'}}>
              <Avatar name={c.first} size={40} i={i} />
              <div style={{flex: 1}}>
                <T size={15.5}>{`${c.first} ${c.last}`}</T>
                <U size={13}>{`${SCHOOL} · ${c.cls}`}</U>
              </div>
              <div style={{width: 52, height: 32, borderRadius: 16, background: on[i] ? TD.ink : TD.line, position: 'relative'}}>
                <div style={{position: 'absolute', top: 4, left: on[i] ? 24 : 4, width: 24, height: 24, borderRadius: 12, background: '#fff'}} />
              </div>
            </div>
          ))}
        </Group>
      </Glow>
    </div>
  </div>
);

/** A glow ring drawn over the screen at a box (logical px in the app area). */
export const Ring: React.FC<{on: number; x: number; y: number; w: number; h: number; r?: number}> = ({on, x, y, w, h, r = TD.rCard}) =>
  on <= 0 ? null : (
    <div style={{position: 'absolute', left: x, top: y, width: w, height: h, borderRadius: r, boxShadow: `0 0 0 ${2 + on * 3}px rgba(79,91,213,${0.55 * on})`, pointerEvents: 'none'}} />
  );

/** "Forgot the PIN?" sheet. */
export const ForgotSheet: React.FC<{appear: number; answer: string; focus?: boolean; caret?: boolean; linkGlow?: number}> = ({appear, answer, focus, caret, linkGlow = 0}) => (
  <Sheet appear={appear}>
    <H size={20}>Forgot the PIN?</H>
    <U size={13.5} style={{marginTop: 4}}>
      Answer the security question for Aisha.
    </U>
    <div style={{height: 14}} />
    <div style={{background: TD.blue, borderRadius: TD.rCard, padding: '14px 16px', display: 'flex', alignItems: 'center', gap: 14}}>
      <Chip icon="help_outline" />
      <T size={15.5} style={{flex: 1}}>
        What is my favourite colour?
      </T>
    </div>
    <div style={{height: 12}} />
    <TextBox label="Your answer" value={answer} focused={focus} caret={caret} />
    <div style={{height: 16}} />
    <Button label="Check answer" />
    <div style={{display: 'flex', justifyContent: 'center', marginTop: 10}}>
      <Glow on={linkGlow} r={12} style={{padding: '6px 10px'}}>
        <T size={14.5} weight={600} color={TD.info}>
          {"I don't remember the answer either"}
        </T>
      </Glow>
    </div>
  </Sheet>
);

/** A simple first page of a report sheet (reports may use the school's brand colour). */
export const ReportPreview: React.FC = () => (
  <div style={{position: 'absolute', inset: 0, display: 'flex', flexDirection: 'column', background: TD.card}}>
    <Header title="Report sheet" />
    <div style={{flex: 1, padding: '8px 16px 16px', overflow: 'hidden'}}>
      <div style={{background: '#fff', boxShadow: '0 6px 20px rgba(0,0,0,0.12)', padding: 16}}>
        <div style={{background: '#1D4ED8', color: '#fff', padding: '10px 12px', textAlign: 'center'}}>
          <T size={14} weight={800} color="#fff">SUNRISE MODEL SCHOOL</T>
          <T size={10} weight={500} color="#fff">REPORT SHEET · 1ST TERM · 2026/2027</T>
        </div>
        <div style={{display: 'flex', justifyContent: 'space-between', margin: '10px 0'}}>
          <T size={11} weight={600}>AISHA BELLO</T>
          <T size={11} weight={600}>BASIC 2</T>
        </div>
        {[['SUBJECT', 'CA', 'EXAM', 'TOTAL', 'GRADE'], ...SUBJECTS.map(([s, t]) => [s, String(Math.round(t * 0.4)), String(t - Math.round(t * 0.4)), String(t), gradeOf(t)])].map((r, i) => (
          <div key={i} style={{display: 'flex', borderBottom: '1px solid #E0E0E0', background: i === 0 ? '#EEF2FF' : 'transparent', padding: '6px 4px'}}>
            {r.map((c, k) => (
              <T key={k} size={10} weight={i === 0 ? 700 : 500} style={{flex: k === 0 ? 2.4 : 1, textAlign: k === 0 ? 'left' : 'center'}}>
                {c}
              </T>
            ))}
          </div>
        ))}
        <div style={{display: 'flex', justifyContent: 'space-between', marginTop: 12}}>
          <T size={10.5} weight={600}>Average: 72.4%</T>
        </div>
        <T size={10} weight={400} color="#555" style={{marginTop: 10}}>{"Class teacher's remark: Aisha is hardworking and kind to others."}</T>
      </div>
    </div>
  </div>
);
