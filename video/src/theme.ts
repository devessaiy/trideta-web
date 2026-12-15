// Light-mode tokens copied from lib/theme/t.dart (Soft Pastel, P9).
export const TD = {
  bg: '#FFFFFF',
  ink: '#0B0B0C',
  onInk: '#FFFFFF',
  muted: '#666B73',
  faint: '#8E939B',
  line: '#E6E7EA',
  card: '#F5F5F7',
  chip: '#FFFFFF',
  mint: '#E6FFFA',
  yellow: '#FFF7E1',
  blue: '#EEF2FF',
  purple: '#FBEEFF',
  red: '#FFEDEE',
  success: '#15803D',
  warning: '#9A5B00',
  danger: '#C62828',
  info: '#4F5BD5',
  rCard: 28,
  rChip: 16,
};

export type Tone = 'success' | 'warning' | 'danger' | 'info' | 'purple' | 'neutral';
export const toneBg = (t: Tone) =>
  ({success: TD.mint, warning: TD.yellow, danger: TD.red, info: TD.blue, purple: TD.purple, neutral: TD.card})[t];
export const toneFg = (t: Tone) =>
  ({success: TD.success, warning: TD.warning, danger: TD.danger, info: TD.info, purple: '#7E3BAF', neutral: TD.ink})[t];

// Same grading as exam_scores / the app (A 75+, B 65+, C 50+, D 40+, E 35+, F).
export const gradeOf = (total: number) =>
  total >= 75 ? 'A' : total >= 65 ? 'B' : total >= 50 ? 'C' : total >= 40 ? 'D' : total >= 35 ? 'E' : 'F';
export const gradeTone = (g: string): Tone =>
  g === 'A' ? 'success' : g === 'B' ? 'info' : g === 'C' || g === 'D' ? 'warning' : 'danger';
