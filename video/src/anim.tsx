// Small animation helpers shared by the admin tutorials.
import React from 'react';
import {ramp} from './ui';
import {TD} from './theme';

/** 0 → 1 → 0: fades in at `a`, out by `b`. */
export const pulse = (f: number, a: number, b: number) => ramp(f, a, a + 10) * (1 - ramp(f, b - 10, b));

/** A full-screen layer that slides in (opaque, so the screen under it doesn't show through). */
export const Layer: React.FC<{a: number; children: React.ReactNode; slide?: boolean}> = ({a, children, slide = true}) =>
  a <= 0 ? null : (
    <div style={{position: 'absolute', inset: 0, background: TD.bg, opacity: a, transform: slide ? `translateX(${(1 - a) * 40}px)` : undefined}}>{children}</div>
  );

/** The part of `text` typed by frame f, starting at `from`, `per` frames a letter. */
export const typed = (text: string, f: number, from: number, per = 2.2) => text.slice(0, Math.max(0, Math.floor((f - from) / per)));

/** Password dots for the typed part of a password. */
export const dots = (text: string, f: number, from: number, per = 3) => '•'.repeat(typed(text, f, from, per).length);

export const blink = (f: number) => Math.floor(f / 15) % 2 === 0;
