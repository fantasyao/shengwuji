import React from 'react';
import {Split, reveal} from '../kit/text.jsx';
import {shot} from '../engine.js';
import {SoundArcs} from '../ui/atoms.jsx';
import {CapsuleHandle} from '../ui/OverlayPanel.jsx';
import {Icon} from '../ui/icons.jsx';

// 开场：一句想法在屏幕上飘着，按住胶囊把它接住，落成一张笔记。
const WAVE = [26, 48, 74, 52, 96, 66, 36, 58, 88, 44, 72, 30, 80, 50, 64, 38];

export function HookView() {
  return <>
    <div className="stage stage-navy">
      <div className="aurora aurora-teal" />
      <div className="aurora aurora-blue" />
      <div className="grain" />
      <div className="vignette" />
    </div>

    <div className="copy hook-copy">
      <div className="kicker">声物记 · 语音随手记</div>
      <div className="headline-en hook-en"><Split text="Catch the thought." by="word" lang="en" /></div>
      <h1 className="headline-zh"><Split text={'一闪而过的，\n接住它'} by="line" lang="zh-CN" /></h1>
      <div className="lead hook-lead">想到就按住说一句，<strong>松手已成笔记</strong>。</div>
    </div>

    <div className="hook-stage">
      <SoundArcs count={4} size={700} className="hook-arcs" />
      <div className="capsule-glow hook-glow" />
      <span className="hook-idea">刚才想说的那句话，<br />去哪了？</span>
      <CapsuleHandle className="hook-capsule" />
      <span className="capsule-press hook-press" />
      <div className="hook-note">
        <div className="hook-note-time"><span>10:24 · 随手记</span><Icon name="mic" size={15} /></div>
        <div className="hook-note-body"><Split text="周三前把阳台的灯修好" by="ch" /></div>
        <div className="hook-note-foot">
          <span className="hook-note-tag">随手记</span>
          <span className="hook-saved"><Icon name="check" size={13} />已保存</span>
        </div>
      </div>
      <div className="hook-wave">
        {WAVE.map((h, i) => <span key={i} style={{height: h}} />)}
      </div>
    </div>
  </>;
}

export const buildHook = () => tl => {
  const s = shot('hook');
  const sec = document.querySelector('section[data-shot="hook"]');
  const q = sel => document.querySelector(`section[data-shot="hook"] ${sel}`);
  const qa = sel => [...document.querySelectorAll(`section[data-shot="hook"] ${sel}`)];

  tl.set(sec, {opacity: 1}, 0);
  tl.set(q('.hook-lead'), {opacity: 1}, 0);
  tl.set(q('.hook-idea'), {opacity: 0}, 0);
  // 胶囊从半透明浮起而不是从无到有：首帧封面要有产品本体
  tl.set(q('.hook-capsule'), {opacity: .42}, 0);
  tl.set(q('.hook-note'), {opacity: 0}, 0);
  tl.set(qa('.hook-note .u'), {opacity: 0}, 0);
  tl.set(q('.hook-saved'), {opacity: 0}, 0);
  tl.set(qa('.hook-arcs .sound-arc'), {opacity: 0}, 0);

  // 首帧即完整画面（平台取第一帧做封面）：文案首帧就清晰可读，只做位移落位、不靠模糊隐藏
  tl.fromTo(q('.kicker'), {x: -14}, {x: 0, duration: .6, ease: 'expo.out'}, 0.2);
  reveal(tl, q('.hook-en'), 0.4, {stagger: .07, from: {y: 14}});
  reveal(tl, q('.headline-zh'), 0.7, {stagger: .18, dur: .9, from: {y: 22}});
  tl.to(q('.hook-lead'), {y: 0, duration: .7, ease: 'expo.out'}, 1.3);
  tl.set(q('.hook-lead'), {y: 14}, 0);

  // 想法浮现，又在按住之前散开
  tl.to(q('.hook-idea'), {opacity: 1, filter: 'blur(0px)', y: 0, duration: .7, ease: 'power2.out'}, 1.2);
  tl.set(q('.hook-idea'), {y: 14, filter: 'blur(4px)'}, 0);
  tl.to(q('.hook-idea'), {opacity: 0, filter: 'blur(9px)', y: -18, duration: .7, ease: 'power2.in'}, 2.25);

  tl.to(q('.hook-capsule'), {opacity: 1, y: 0, duration: .8, ease: 'expo.out'}, 1.5);
  tl.set(q('.hook-capsule'), {y: 34}, 0);

  // 按下：外圈扩散 + 胶囊轻压
  tl.set(q('.hook-press'), {scale: .55, opacity: 0}, 0);
  tl.fromTo(q('.hook-press'), {scale: .55, opacity: .85}, {scale: 1.9, opacity: 0, duration: .95, ease: 'expo.out'}, 2.4);
  tl.to(q('.hook-capsule'), {scaleY: .965, scaleX: 1.02, duration: .12, ease: 'power2.in'}, 2.4);
  tl.to(q('.hook-capsule'), {scaleY: 1, scaleX: 1, duration: .45, ease: 'back.out(2)'}, 2.52);
  tl.to(q('.hook-glow'), {opacity: .9, scale: 1.12, duration: .5, ease: 'power2.out'}, 2.4);
  tl.to(q('.hook-glow'), {opacity: .55, scale: 1, duration: .9, ease: 'power2.inOut'}, 2.9);

  // 四道声波从按钮扩散
  ['0', '1', '2', '3'].forEach((n, i) => {
    const el = q('.hook-arcs .arc-' + n);
    tl.fromTo(el, {scale: .42, opacity: 0}, {scale: 1.5, opacity: .55, duration: 1.2, ease: 'power2.out'}, 2.4 + i * .16);
    tl.to(el, {opacity: 0, duration: .9, ease: 'power1.in'}, 3.0 + i * .16);
  });

  // 波形起搏
  tl.fromTo(qa('.hook-wave span'), {scaleY: .22}, {scaleY: 1, duration: .55, stagger: .035, ease: 'power2.out'}, .9);
  tl.to(qa('.hook-wave span'), {scaleY: .45, duration: .38, stagger: {each: .02, yoyo: true, repeat: 3}, ease: 'sine.inOut'}, 2.5);

  // 笔记成形，文字逐字写入
  tl.to(q('.hook-note'), {opacity: 1, y: 0, rotate: 0, duration: .85, ease: 'expo.out'}, 3.4);
  tl.set(q('.hook-note'), {y: 70, rotate: -5}, 0);
  reveal(tl, q('.hook-note-body'), 3.75, {stagger: .045, dur: .28, from: {opacity: 0}, ease: 'none'});
  tl.to(q('.hook-saved'), {opacity: 1, y: 0, duration: .45, ease: 'expo.out'}, 5.1);
  tl.set(q('.hook-saved'), {y: 8}, 0);
  tl.to(q('.hook-note'), {y: -6, duration: s.end - s.start - 5.6, ease: 'sine.inOut'}, 5.6);
};
