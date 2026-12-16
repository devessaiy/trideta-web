// Compositions for the Skynex website: one still per Trideta screen
// ("web-shot-<id>", a phone on a transparent background) and the film ("web-film").
import React from 'react';
import {Composition} from 'remotion';
import {FPS} from '../kit';
import {FRAME_H, FRAME_W, PhoneFrame, SHOTS, ShotId} from './screens';
import {FILM_FRAMES, Film} from './Film';

export const WebCompositions: React.FC = () => (
  <>
    {(Object.keys(SHOTS) as ShotId[]).map((id) => {
      const Screen = SHOTS[id];
      const Still = () => (
        <PhoneFrame shadow={false}>
          <Screen />
        </PhoneFrame>
      );
      return <Composition key={id} id={`web-shot-${id}`} component={Still} durationInFrames={1} fps={FPS} width={FRAME_W} height={FRAME_H} />;
    })}
    <Composition id="web-film" component={Film} durationInFrames={FILM_FRAMES} fps={FPS} width={1920} height={1080} />
  </>
);
