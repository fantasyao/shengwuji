import React from 'react';
import {Split, reveal} from '../kit/text.jsx';
import {shot} from '../engine.js';
import {SoundArcs, Tag} from '../ui/atoms.jsx';

// 品牌页：三道声波从图标扩散，名字与三件事落位。
export function BrandView() {
  return <>
    <div className="stage stage-navy">
      <div className="aurora aurora-blue" />
      <div className="aurora aurora-teal" />
      <div className="grain" />
      <div className="vignette" />
    </div>

    <div className="copy brand-copy">
      <div className="kicker">完全离线 · 语音随手记</div>
      <div className="brand-name"><Split text="声物记" by="ch" lang="zh-CN" /></div>
      <div className="brand-en">SHENGWUJI</div>
      <div className="brand-tag">声音落下，东西有记</div>
      <div className="pillars">
        <Tag>离线识别</Tag>
        <Tag tone="blue">悬浮随手记</Tag>
        <Tag tone="gold">写进笔记库</Tag>
      </div>
    </div>

    <div className="brand-stage">
      <SoundArcs count={5} size={620} className="brand-arcs" />
      <div className="brand-icon"><img src="/icon/app-icon.png" alt="声物记" /></div>
    </div>
  </>;
}

export const buildBrand = () => tl => {
  const s = shot('brand');
  const sec = document.querySelector('section[data-shot="brand"]');
  const q = sel => document.querySelector(`section[data-shot="brand"] ${sel}`);
  const qa = sel => [...document.querySelectorAll(`section[data-shot="brand"] ${sel}`)];

  tl.fromTo(sec, {opacity: 0}, {opacity: 1, duration: .5, ease: 'power2.out'}, s.start - .35);
  tl.set([q('.kicker'), q('.brand-en'), q('.brand-tag')], {opacity: 0}, 0);
  tl.set(qa('.pillars .tag'), {opacity: 0}, 0);
  tl.set(qa('.brand-name .u'), {opacity: 0}, 0);
  tl.set(q('.brand-icon'), {opacity: 0}, 0);
  tl.set(qa('.brand-arcs .sound-arc'), {opacity: 0}, 0);

  // 图标在上一镜淡出时就开始落位：切点（7.5s）不留半秒空场
  tl.fromTo(q('.brand-icon'), {opacity: 0, scale: .78, rotate: -6}, {opacity: 1, scale: 1, rotate: 0, duration: 1.0, ease: 'expo.out'}, s.start - .15);
  tl.fromTo(q('.kicker'), {opacity: 0, x: -16}, {opacity: 1, x: 0, duration: .6, ease: 'expo.out'}, s.start + .55);

  // 三道主声波 + 两道余波
  ['0', '1', '2', '3', '4'].forEach((n, i) => {
    const el = q('.brand-arcs .arc-' + n);
    tl.fromTo(el, {scale: .5, opacity: 0}, {scale: 1.35 + i * .1, opacity: .5 - i * .07, duration: 1.5, ease: 'power2.out'}, s.start + .7 + i * .14);
    tl.to(el, {opacity: 0, duration: 1.1, ease: 'power1.in'}, s.start + 1.3 + i * .14);
  });

  reveal(tl, q('.brand-name'), s.start + 1.1, {stagger: .12, dur: .85, from: {opacity: 0, y: 40, filter: 'blur(14px)'}});
  tl.to(q('.brand-en'), {opacity: 1, y: 0, duration: .7, ease: 'expo.out'}, s.start + 1.5);
  tl.set(q('.brand-en'), {y: 14}, 0);
  tl.to(q('.brand-tag'), {opacity: 1, y: 0, duration: .7, ease: 'expo.out'}, s.start + 1.9);
  tl.set(q('.brand-tag'), {y: 14}, 0);
  tl.to(qa('.pillars .tag'), {opacity: 1, y: 0, duration: .6, stagger: .12, ease: 'expo.out'}, s.start + 2.4);
  tl.set(qa('.pillars .tag'), {y: 16}, 0);
};
