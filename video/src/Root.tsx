import React from 'react';
import {AbsoluteFill, Composition} from 'remotion';
import {FPS, Tutorial} from './kit';
import {TUTORIALS} from './tutorials';
import {WebCompositions} from './web';

// Every tutorial is laid out on a 1080 x 1920 canvas. "<id>" is the 720 x 1280
// version for the app (small for mobile data); "<id>-hd" is full size, for sharing.
export const RemotionRoot: React.FC = () => (
  <>
    {TUTORIALS.map((t) => {
      const Video = () => <Tutorial voiceDir={t.id} scenes={t.scenes} durations={t.durations} script={t.script} />;
      const Small = () => (
        <AbsoluteFill style={{overflow: 'hidden'}}>
          <div style={{width: 1080, height: 1920, transform: 'scale(0.6666667)', transformOrigin: 'top left', position: 'relative'}}>
            <Video />
          </div>
        </AbsoluteFill>
      );
      return (
        <React.Fragment key={t.id}>
          <Composition id={t.id} component={Small} durationInFrames={t.frames} fps={FPS} width={720} height={1280} />
          <Composition id={`${t.id}-hd`} component={Video} durationInFrames={t.frames} fps={FPS} width={1080} height={1920} />
        </React.Fragment>
      );
    })}
    <WebCompositions />
  </>
);
