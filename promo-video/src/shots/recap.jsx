import React from 'react';
import {Split, reveal} from '../kit/text.jsx';
import {shot} from '../engine.js';
import {Icon} from '../ui/icons.jsx';
import {SoundArcs} from '../ui/atoms.jsx';

// 复盘：一天里的三个时刻，对应三种用法。
const CARDS = [
  {
    cls: 'c1',
    time: '09:12',
    icon: 'editNote',
    main: '随手记',
    example: '路上想起一句：周三前修阳台灯。说完就存好了。',
  },
  {
    cls: 'c2',
    time: '14:30',
    icon: 'inventory',
    main: '找东西',
    example: '电风扇在哪？清单直接回：在桌上。',
  },
  {
    cls: 'c3',
    time: '21:40',
    icon: 'file',
    main: '进笔记库',
    example: '当天笔记已经写进归档夹，录音和截图都在。',
  },
];

export function RecapView() {
  return <>
    <div className="stage stage-navy">
      <div className="aurora aurora-teal" />
      <div className="aurora aurora-blue" />
      <div className="grain" />
      <div className="vignette" />
    </div>

    <SoundArcs count={4} size={1100} className="recap-arcs" />

    <div className="recap-head">
      <div className="kicker">一天里</div>
      <div className="headline-en"><Split text="Three things less forgotten." by="word" lang="en" /></div>
      <h1 className="headline-zh"><Split text="少忘三件事" by="ch" lang="zh-CN" /></h1>
    </div>

    {CARDS.map((c, i) => (
      <div className={'day-card ' + c.cls + ' card-' + (i + 1)} key={c.time}>
        <div className="day-time">{c.time}</div>
        <div className="day-main"><Icon name={c.icon} size={34} />{c.main}</div>
        <div className="day-example">{c.example}</div>
      </div>
    ))}

    <div className="recap-foot">随手记 · 找东西 · 写进笔记库</div>
  </>;
}

export const buildRecap = () => tl => {
  const s = shot('recap');
  const sec = document.querySelector('section[data-shot="recap"]');
  const q = sel => document.querySelector(`section[data-shot="recap"] ${sel}`);
  const qa = sel => [...document.querySelectorAll(`section[data-shot="recap"] ${sel}`)];

  // 硬切（DIRECTION「其余硬切」）：淡入会让上一镜的文件夹在 52.05–52.5 被深色底一点点盖掉，
  // 中间半秒只剩空底色；改成切点即换镜，文案在切点前就开动，切进来已是「正在写」的画面
  tl.set(sec, {opacity: 0}, 0);
  tl.set(sec, {opacity: 1}, s.start);
  tl.set(q('.kicker'), {opacity: 0}, 0);
  tl.set(qa('.day-card'), {opacity: 0}, 0);
  tl.set(q('.recap-foot'), {opacity: 0}, 0);
  tl.set(qa('.recap-arcs .sound-arc'), {opacity: 0}, 0);

  // 文案要「切进来就已写完、且已清晰」：首版 -0.5/-0.45 起，末字（word 拆分公司还多出空格单元）
  // 到切点才走到一半，52.5 帧上「事」「FORGOTTEN.」留着 blur 重影（stills-fix14 实测）。
  // 按「末单元起点 + dur」倒推：en 7 单元 .3+.7、zh 5 单元 .32+.7，都在 0 前收住
  tl.fromTo(q('.kicker'), {opacity: 0, y: 14}, {opacity: 1, y: 0, duration: .6, ease: 'expo.out'}, s.start - .85);
  reveal(tl, q('.headline-en'), s.start - 1.2, {stagger: .05});
  reveal(tl, q('.headline-zh'), s.start - 1.25, {stagger: .08, dur: .7});

  ['0', '1', '2'].forEach((n, i) => {
    const el = q('.recap-arcs .arc-' + n);
    tl.fromTo(el, {scale: .55, opacity: 0}, {scale: 1.15, opacity: .28, duration: 1.6, ease: 'power2.out'}, s.start + .5 + i * .15);
  });

  tl.fromTo(q('.card-1'), {opacity: 0, y: 70, rotate: -4}, {opacity: 1, y: 0, rotate: -1.5, duration: .8, ease: 'back.out(1.5)'}, s.start + .4);
  tl.fromTo(q('.card-2'), {opacity: 0, y: 70, rotate: 3}, {opacity: 1, y: 0, rotate: 1.2, duration: .8, ease: 'back.out(1.5)'}, s.start + 1.6);
  tl.fromTo(q('.card-3'), {opacity: 0, y: 70, rotate: -2}, {opacity: 1, y: 0, rotate: .8, duration: .8, ease: 'back.out(1.5)'}, s.start + 2.8);

  tl.to(q('.recap-foot'), {opacity: 1, duration: .6, ease: 'power2.out'}, s.start + 3.5);
};
