import React from 'react';
import {cancelRender, continueRender, delayRender, interpolate, spring, staticFile, useCurrentFrame, useVideoConfig} from 'remotion';
import {TD, Tone, toneBg, toneFg} from './theme';
import {ICONS, IconName} from './icons';

// Fonts are kept in public/fonts so rendering needs no internet (Chrome's
// font downloads kept timing out). Latin subsets from Google Fonts (OFL).
export const POPPINS = 'Poppins';
export const ROBOTO = 'Roboto';
const FONT_FACES: [string, string, string][] = [
  [POPPINS, 'poppins-500.woff2', '500'],
  [POPPINS, 'poppins-600.woff2', '600'],
  [POPPINS, 'poppins-700.woff2', '700'],
  [ROBOTO, 'roboto.woff2', '100 900'],
];
if (typeof document !== 'undefined') {
  const handle = delayRender('Loading local fonts');
  Promise.all(
    FONT_FACES.map(([family, file, weight]) => {
      const face = new FontFace(family, `url(${staticFile('fonts/' + file)}) format('woff2')`, {weight, style: 'normal'});
      document.fonts.add(face);
      return face.load();
    }),
  )
    .then(() => continueRender(handle))
    .catch((e) => cancelRender(e));
}

// ---------- primitives (sizes are Flutter logical pixels) ----------

export const Icon: React.FC<{name: IconName; size: number; color?: string; style?: React.CSSProperties}> = ({
  name,
  size,
  color = TD.ink,
  style,
}) => (
  <div
    style={{
      width: size,
      height: size,
      flexShrink: 0,
      backgroundColor: color,
      WebkitMaskImage: `url(${ICONS[name]})`,
      maskImage: `url(${ICONS[name]})`,
      WebkitMaskSize: 'contain',
      maskSize: 'contain',
      WebkitMaskRepeat: 'no-repeat',
      maskRepeat: 'no-repeat',
      WebkitMaskPosition: 'center',
      maskPosition: 'center',
      ...style,
    }}
  />
);

export const H: React.FC<{size?: number; color?: string; children: React.ReactNode; style?: React.CSSProperties}> = ({
  size = 22,
  color = TD.ink,
  children,
  style,
}) => (
  <div style={{fontFamily: POPPINS, fontWeight: 600, fontSize: size, letterSpacing: -0.5, lineHeight: 1.2, color, ...style}}>
    {children}
  </div>
);

export const T: React.FC<{size?: number; color?: string; weight?: number; children: React.ReactNode; style?: React.CSSProperties}> = ({
  size = 16,
  color = TD.ink,
  weight = 500,
  children,
  style,
}) => <div style={{fontFamily: ROBOTO, fontSize: size, fontWeight: weight, color, lineHeight: 1.35, ...style}}>{children}</div>;

export const U: React.FC<{size?: number; children: React.ReactNode; style?: React.CSSProperties}> = ({size = 14, children, style}) => (
  <T size={size} weight={400} color={TD.muted} style={style}>
    {children}
  </T>
);

export const Label: React.FC<{text: string}> = ({text}) => (
  <div style={{padding: '18px 4px 10px', fontFamily: ROBOTO, fontSize: 12, fontWeight: 600, letterSpacing: 1, color: TD.muted}}>
    {text.toUpperCase()}
  </div>
);

export const Chip: React.FC<{icon?: IconName; size?: number; bg?: string; color?: string; children?: React.ReactNode}> = ({
  icon,
  size = 48,
  bg = TD.chip,
  color = TD.ink,
  children,
}) => (
  <div
    style={{
      width: size,
      height: size,
      borderRadius: TD.rChip,
      background: bg,
      display: 'flex',
      alignItems: 'center',
      justifyContent: 'center',
      flexShrink: 0,
    }}
  >
    {children ?? (icon ? <Icon name={icon} size={size * 0.46} color={color} /> : null)}
  </div>
);

export const Card: React.FC<{
  color?: string;
  icon?: IconName;
  title?: string;
  subtitle?: string;
  children?: React.ReactNode;
  padding?: string;
  style?: React.CSSProperties;
}> = ({color = TD.card, icon, title, subtitle, children, padding = '14px 16px', style}) => (
  <div style={{background: color, borderRadius: TD.rCard, padding, marginBottom: 8, ...style}}>
    {children ?? (
      <div style={{display: 'flex', alignItems: 'center', gap: 14}}>
        {icon && <Chip icon={icon} />}
        <div style={{flex: 1}}>
          {title && <T>{title}</T>}
          {subtitle && <U style={{marginTop: 3}}>{subtitle}</U>}
        </div>
      </div>
    )}
  </div>
);

export const Tag: React.FC<{text: string; tone?: Tone; icon?: IconName}> = ({text, tone = 'neutral', icon}) => {
  const fg = toneFg(tone);
  return (
    <div
      style={{
        display: 'inline-flex',
        alignItems: 'center',
        gap: 5,
        padding: '5px 10px',
        borderRadius: 12,
        background: tone === 'neutral' ? TD.chip : toneBg(tone),
      }}
    >
      {icon && <Icon name={icon} size={13} color={fg} />}
      <T size={12} weight={600} color={fg}>
        {text}
      </T>
    </div>
  );
};

export const Button: React.FC<{label: string; icon?: IconName; disabled?: boolean; loading?: number; pressed?: number}> = ({
  label,
  icon,
  disabled,
  loading,
  pressed = 0,
}) => {
  const bg = disabled ? TD.line : TD.ink;
  const fg = disabled ? TD.faint : TD.onInk;
  return (
    <div
      style={{
        height: 56,
        borderRadius: 999,
        background: bg,
        display: 'flex',
        alignItems: 'center',
        justifyContent: 'center',
        gap: 8,
        transform: `scale(${1 - pressed * 0.04})`,
      }}
    >
      {loading !== undefined ? (
        <Spinner color={fg} t={loading} />
      ) : (
        <>
          {icon && <Icon name={icon} size={20} color={fg} />}
          <div style={{fontFamily: POPPINS, fontWeight: 600, fontSize: 16, color: fg}}>{label}</div>
        </>
      )}
    </div>
  );
};

export const Spinner: React.FC<{color: string; t: number; size?: number}> = ({color, t, size = 22}) => (
  <svg width={size} height={size} viewBox="0 0 24 24" style={{transform: `rotate(${t * 12}deg)`}}>
    <circle cx="12" cy="12" r="10" fill="none" stroke={color} strokeWidth="2.4" strokeDasharray="44 20" strokeLinecap="round" />
  </svg>
);

// Material "filled" text field as themed in app_theme.dart.
export const Field: React.FC<{label: string; value?: string; icon: IconName; focused?: boolean}> = ({label, value, icon, focused}) => (
  <div
    style={{
      height: 58,
      borderRadius: 26,
      background: TD.card,
      display: 'flex',
      alignItems: 'center',
      padding: '0 14px 0 14px',
      gap: 12,
      boxShadow: focused ? `inset 0 0 0 1.4px ${TD.ink}` : 'none',
      flexShrink: 0,
    }}
  >
    <Icon name={icon} size={20} color={TD.muted} />
    <div style={{flex: 1, minWidth: 0}}>
      {value ? (
        <>
          <T size={12} color={focused ? TD.ink : TD.muted} weight={focused ? 500 : 400}>
            {label}
          </T>
          <T size={16} weight={400} style={{whiteSpace: 'nowrap', overflow: 'hidden', textOverflow: 'ellipsis'}}>
            {value}
          </T>
        </>
      ) : (
        <T size={15} weight={400} color={TD.muted}>
          {label}
        </T>
      )}
    </div>
    <Icon name="keyboard_arrow_down" size={24} color={TD.muted} />
  </div>
);

export const Header: React.FC<{title: string; trailing?: IconName}> = ({title, trailing}) => (
  <div style={{height: 44, display: 'flex', alignItems: 'center', margin: '8px 20px 6px'}}>
    <div style={{width: 44, height: 44, borderRadius: 22, background: TD.card, display: 'flex', alignItems: 'center', justifyContent: 'center'}}>
      <Icon name="arrow_back" size={22} />
    </div>
    <H size={18} style={{flex: 1, textAlign: 'center'}}>
      {title}
    </H>
    {trailing ? (
      <div style={{width: 44, height: 44, borderRadius: 22, background: TD.card, display: 'flex', alignItems: 'center', justifyContent: 'center'}}>
        <Icon name={trailing} size={22} />
      </div>
    ) : (
      <div style={{width: 44}} />
    )}
  </div>
);

export const Dialog: React.FC<{icon: IconName; iconColor: string; iconBg: string; title: string; message: string; ok: string; appear: number}> = ({
  icon,
  iconColor,
  iconBg,
  title,
  message,
  ok,
  appear,
}) => (
  <div
    style={{
      position: 'absolute',
      inset: 0,
      background: `rgba(0,0,0,${0.32 * appear})`,
      display: 'flex',
      alignItems: 'center',
      justifyContent: 'center',
      padding: 28,
    }}
  >
    <div
      style={{
        background: TD.bg,
        borderRadius: 32,
        padding: '26px 22px 20px',
        width: '100%',
        opacity: appear,
        transform: `scale(${0.9 + 0.1 * appear})`,
        display: 'flex',
        flexDirection: 'column',
        alignItems: 'center',
        textAlign: 'center',
      }}
    >
      <Chip icon={icon} size={56} bg={iconBg} color={iconColor} />
      <H size={20} style={{marginTop: 16}}>
        {title}
      </H>
      <U size={14.5} style={{marginTop: 8, lineHeight: 1.45}}>
        {message}
      </U>
      <div style={{width: '100%', marginTop: 20}}>
        <Button label={ok} />
      </div>
    </div>
  </div>
);

// ---------- motion helpers ----------

export const useSpring = (delay = 0, config = {damping: 200}) => {
  const frame = useCurrentFrame();
  const {fps} = useVideoConfig();
  return spring({frame: frame - delay, fps, config});
};

export const ramp = (frame: number, from: number, to: number) =>
  interpolate(frame, [from, to], [0, 1], {extrapolateLeft: 'clamp', extrapolateRight: 'clamp'});

/** A finger-tap marker: grows in, then a ripple ring at `at`. */
export const Tap: React.FC<{x: number; y: number; at: number; show?: [number, number]}> = ({x, y, at, show}) => {
  const frame = useCurrentFrame();
  const [s, e] = show ?? [at - 18, at + 14];
  if (frame < s || frame > e) return null;
  const inP = ramp(frame, s, s + 8);
  const outP = ramp(frame, e - 6, e);
  const ring = ramp(frame, at, at + 12);
  const press = frame >= at && frame < at + 6 ? 0.85 : 1;
  return (
    <div style={{position: 'absolute', left: x, top: y, pointerEvents: 'none', opacity: inP * (1 - outP)}}>
      {frame >= at && (
        <div
          style={{
            position: 'absolute',
            left: -10 - ring * 30,
            top: -10 - ring * 30,
            width: 20 + ring * 60,
            height: 20 + ring * 60,
            borderRadius: '50%',
            border: '3px solid rgba(11,11,12,0.55)',
            opacity: 1 - ring,
          }}
        />
      )}
      <div
        style={{
          position: 'absolute',
          left: -17,
          top: -17,
          width: 34,
          height: 34,
          borderRadius: '50%',
          background: 'rgba(11,11,12,0.28)',
          border: '2.5px solid rgba(255,255,255,0.95)',
          boxShadow: '0 4px 14px rgba(0,0,0,0.25)',
          transform: `scale(${press})`,
        }}
      />
    </div>
  );
};

// ---------- more app widgets (lib/widgets/t_widgets.dart) ----------

/** TSegmented: two or more tabs in a grey pill, the chosen one in black. */
export const Segmented: React.FC<{labels: string[]; index: number}> = ({labels, index}) => (
  <div style={{display: 'flex', padding: 5, background: TD.card, borderRadius: 27, flexShrink: 0}}>
    {labels.map((l, i) => (
      <div
        key={i}
        style={{
          flex: 1,
          height: 44,
          borderRadius: 22,
          background: i === index ? TD.ink : 'transparent',
          display: 'flex',
          alignItems: 'center',
          justifyContent: 'center',
        }}
      >
        <T size={14.5} weight={600} color={i === index ? TD.onInk : TD.ink}>
          {l}
        </T>
      </div>
    ))}
  </div>
);

const PASTELS = [TD.blue, TD.yellow, TD.mint, TD.purple, TD.red];
/** TAvatar without a photo: the first letter on a pastel circle. */
export const Avatar: React.FC<{name: string; size?: number; i?: number}> = ({name, size = 42, i = 0}) => (
  <div
    style={{
      width: size,
      height: size,
      borderRadius: size / 2,
      background: PASTELS[i % PASTELS.length],
      display: 'flex',
      alignItems: 'center',
      justifyContent: 'center',
      flexShrink: 0,
    }}
  >
    <H size={size * 0.4}>{name.trim().slice(0, 1).toUpperCase()}</H>
  </div>
);

export const Pill: React.FC<{text: string; bg?: string; color?: string; icon?: IconName; small?: boolean; pressed?: number}> = ({
  text,
  bg = TD.card,
  color = TD.ink,
  icon,
  small,
  pressed = 0,
}) => (
  <div
    style={{
      display: 'inline-flex',
      alignItems: 'center',
      gap: 6,
      padding: small ? '7px 12px' : '10px 16px',
      borderRadius: 999,
      background: bg,
      transform: `scale(${1 - pressed * 0.05})`,
    }}
  >
    {icon && <Icon name={icon} size={small ? 15 : 16} color={color} />}
    <T size={small ? 13 : 14.5} weight={600} color={color}>
      {text}
    </T>
  </div>
);

/** Filled text box (InputDecoration with labelText) as themed in app_theme.dart. */
export const TextBox: React.FC<{label: string; value?: string; focused?: boolean; caret?: boolean; lines?: number; trailing?: IconName; bg?: string}> = ({
  label,
  value,
  focused,
  caret,
  lines = 1,
  trailing,
  bg = TD.card,
}) => (
  <div
    style={{
      minHeight: lines > 1 ? 40 + lines * 20 : 58,
      borderRadius: 26,
      background: bg,
      padding: '9px 16px',
      display: 'flex',
      alignItems: lines > 1 ? 'flex-start' : 'center',
      boxShadow: focused ? `inset 0 0 0 1.4px ${TD.ink}` : 'none',
      flexShrink: 0,
    }}
  >
    <div style={{flex: 1, minWidth: 0}}>
      {value || focused ? (
        <>
          <T size={12} color={focused ? TD.ink : TD.muted} weight={focused ? 500 : 400}>
            {label}
          </T>
          <T size={15.5} weight={400} style={{lineHeight: 1.35}}>
            {value}
            {caret && <span style={{borderLeft: `2px solid ${TD.ink}`, marginLeft: 1}}>&#8203;</span>}
          </T>
        </>
      ) : (
        <T size={15} weight={400} color={TD.muted} style={{paddingTop: lines > 1 ? 8 : 0}}>
          {label}
        </T>
      )}
    </div>
    {trailing && <Icon name={trailing} size={18} color={TD.muted} />}
  </div>
);

/** TRow inside a TGroup. */
export const Row: React.FC<{icon?: IconName; chipBg?: string; chipColor?: string; title: string; subtitle?: string; titleColor?: string; chevron?: boolean}> = ({
  icon,
  chipBg = TD.chip,
  chipColor = TD.ink,
  title,
  subtitle,
  titleColor = TD.ink,
  chevron = true,
}) => (
  <div style={{display: 'flex', alignItems: 'center', gap: 14, padding: '12px 16px'}}>
    {icon && <Chip icon={icon} size={40} bg={chipBg} color={chipColor} />}
    <div style={{flex: 1}}>
      <T size={15.5} color={titleColor}>
        {title}
      </T>
      {subtitle && <U size={13}>{subtitle}</U>}
    </div>
    {chevron && <Icon name="chevron_right" size={22} color={TD.muted} />}
  </div>
);

export const Group: React.FC<{bg?: string; children: React.ReactNode}> = ({bg = TD.card, children}) => (
  <div style={{background: bg, borderRadius: TD.rCard, overflow: 'hidden', marginBottom: 8}}>
    {React.Children.toArray(children).map((c, i) => (
      <div key={i} style={{borderTop: i > 0 ? `1px solid ${TD.line}` : 'none', marginLeft: i > 0 ? 0 : 0}}>
        {c}
      </div>
    ))}
  </div>
);

/** TNotice: a pastel box with an icon chip, optional bold title, and text. */
export const Notice: React.FC<{tone: Tone; icon: IconName; title?: string; text: string}> = ({tone, icon, title, text}) => (
  <div style={{background: toneBg(tone), borderRadius: 22, padding: '14px 16px 14px 14px', display: 'flex', gap: 12, marginBottom: 10}}>
    <Chip icon={icon} size={36} color={toneFg(tone)} />
    <div style={{flex: 1}}>
      {title && (
        <T size={15} weight={600} color={toneFg(tone)}>
          {title}
        </T>
      )}
      <T size={13.5} weight={400} style={{marginTop: title ? 3 : 0, lineHeight: 1.4}}>
        {text}
      </T>
    </div>
  </div>
);

/** The black snack bar at the bottom of the screen. */
export const Snack: React.FC<{text: string; appear: number; bottom?: number}> = ({text, appear, bottom = 18}) =>
  appear <= 0 ? null : (
    <div
      style={{
        position: 'absolute',
        left: 16,
        right: 16,
        bottom,
        background: TD.ink,
        borderRadius: 18,
        padding: '15px 18px',
        opacity: appear,
        transform: `translateY(${(1 - appear) * 30}px)`,
      }}
    >
      <T size={14.5} weight={500} color="#fff">
        {text}
      </T>
    </div>
  );

/** A bottom sheet sliding up over a dimmed screen. */
export const Sheet: React.FC<{appear: number; children: React.ReactNode}> = ({appear, children}) => (
  <div style={{position: 'absolute', inset: 0, background: `rgba(0,0,0,${0.4 * appear})`}}>
    <div
      style={{
        position: 'absolute',
        left: 0,
        right: 0,
        bottom: 0,
        background: TD.bg,
        borderRadius: '28px 28px 0 0',
        padding: '12px 20px 26px',
        transform: `translateY(${(1 - appear) * 100}%)`,
      }}
    >
      <div style={{width: 40, height: 4, borderRadius: 2, background: TD.line, margin: '0 auto 16px'}} />
      {children}
    </div>
  </div>
);
