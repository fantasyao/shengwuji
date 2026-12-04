import React from 'react';
import {Split, reveal} from '../kit/text.jsx';
import {shot} from '../engine.js';
import {SoundArcs} from '../ui/atoms.jsx';

// 收尾：图标、名字、一句话。
export function CloseView() {
  return <>
    <div className="stage stage-navy">
      <div className="aurora aurora-teal" />
      <div className="aurora aurora-blue" />
      <div className="grain" />
      <div className="vignette" />
    </div>

    <SoundArcs count={3} size={1400} className="close-arcs" />

    <div className="close-wrap">
      <div className="close-icon"><img src="/icon/app-icon.png" alt="声物记" /></div>
      <div className="close-name"><Split text="声物记" by="ch" lang="zh-CN" /></div>
      <div className="close-tag">说一句，就不怕忘</div>
      <div className="close-line" />
      <div className="close-small">完全离线 · 数据只在你的设备里</div>
    </div>
  </>;
}

export const buildClose = () => tl => {
  const s = shot('close');
  const sec = document.querySelector('section[data-shot="close"]');
  const q = sel => document.querySelector(`section[data-shot="close"] ${sel}`);
  const qa = sel => [...document.querySelectorAll(`section[data-shot="close"] ${sel}`)];

  tl.fromTo(sec, {opacity: 0}, {opacity: 1, duration: .5, ease: 'power2.out'}, s.start - .35);
  tl.set([q('.close-icon'), q('.close-tag'), q('.close-line'), q('.close-small')], {opacity: 0}, 0);
  tl.set(qa('.close-name .u'), {opacity: 0}, 0);
  tl.set(qa('.close-arcs .sound-arc'), {opacity: 0}, 0);

  // 收尾只 2.5 秒：图标从上一镜淡入时就开始落位（不留空场），58.2 的落定音正好对上图标停稳
  tl.fromTo(q('.close-icon'), {opacity: 0, scale: .8, rotate: -5}, {opacity: 1, scale: 1, rotate: 0, duration: .85, ease: 'expo.out'}, s.start - .2);
  reveal(tl, q('.close-name'), s.start + .05, {stagger: .1, dur: .7, from: {opacity: 0, y: 50, filter: 'blur(14px)'}});
  tl.to(q('.close-tag'), {opacity: 1, y: 0, duration: .65, ease: 'expo.out'}, s.start + .45);
  tl.set(q('.close-tag'), {y: 18}, 0);
  tl.to(q('.close-line'), {opacity: 1, scaleX: 1, duration: .5, ease: 'expo.out'}, s.start + .65);
  tl.set(q('.close-line'), {scaleX: 0}, 0);
  tl.to(q('.close-small'), {opacity: 1, duration: .5, ease: 'power2.out'}, s.start + .8);

  ['0', '1', '2'].forEach((n, i) => {
    const el = q('.close-arcs .arc-' + n);
    tl.fromTo(el, {scale: .62, opacity: 0}, {scale: 1.06, opacity: .22, duration: 1.5, ease: 'power2.out'}, s.start - .1 + i * .12);
  });
};
