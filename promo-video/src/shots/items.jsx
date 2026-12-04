import React from 'react';
import {Split, reveal} from '../kit/text.jsx';
import {shot} from '../engine.js';
import {ItemsBoard, StorageBoxes, HandsfreeTag} from '../ui/ItemsBoard.jsx';
import {Icon} from '../ui/icons.jsx';

// 物品清单：搬家模式持续收音，一句话拆成物品 + 位置；再问一句，直接给答案。
export function ItemsView() {
  return <>
    <div className="stage stage-navy">
      <div className="aurora aurora-teal" />
      <div className="grain" />
      <div className="vignette" />
    </div>

    <div className="copy copy-items">
      <div className="kicker">物品清单 · 语音整理</div>
      <div className="headline-en"><Split text="Ask where it is." by="word" lang="en" /></div>
      <h1 className="headline-zh"><Split text={'东西放哪儿，\n问一句'} by="line" lang="zh-CN" /></h1>
      <div className="lead">说「洗发露在 3 号箱子」，<br />自动拆成物品和位置；<br />问「电风扇在哪」，直接给出去处。</div>
      <div className="items-note"><Icon name="mic" size={20} />搬家时双手忙，也能一直记</div>
    </div>

    <StorageBoxes />
    <ItemsBoard />
    <span className="fly-chip fc-1">洗发露 · 3 号箱</span>
    <span className="fly-chip fc-2">牙刷 · 厨房推车</span>
    <HandsfreeTag />
  </>;
}

export const buildItems = () => tl => {
  const s = shot('items');
  const sec = document.querySelector('section[data-shot="items"]');
  const q = sel => document.querySelector(`section[data-shot="items"] ${sel}`);
  const qa = sel => [...document.querySelectorAll(`section[data-shot="items"] ${sel}`)];

  tl.fromTo(sec, {opacity: 0}, {opacity: 1, duration: .5, ease: 'power2.out'}, s.start - .35);
  tl.set([q('.kicker'), q('.lead'), q('.items-note')], {opacity: 0}, 0);
  tl.set(q('.items-board'), {opacity: 0}, 0);
  tl.set(qa('.item-row'), {opacity: 0, x: 26}, 0);
  tl.set(qa('.storage-boxes .container-shape'), {opacity: 0}, 0);
  tl.set(q('.query-bar'), {opacity: 0}, 0);
  tl.set(q('.answer-card'), {opacity: 0}, 0);
  tl.set(q('.handsfree-tag'), {opacity: 0}, 0);
  tl.set(qa('.fly-chip'), {opacity: 0}, 0);

  tl.fromTo(q('.kicker'), {opacity: 0, x: -14}, {opacity: 1, x: 0, duration: .55, ease: 'expo.out'}, s.start + .2);
  reveal(tl, q('.headline-en'), s.start + .45, {stagger: .06});
  reveal(tl, q('.headline-zh'), s.start + .65, {stagger: .18, dur: .85});
  tl.to(q('.lead'), {opacity: 1, y: 0, duration: .7, ease: 'expo.out'}, s.start + 1.25);
  tl.set(q('.lead'), {y: 18}, 0);
  tl.to(q('.items-note'), {opacity: 1, y: 0, duration: .6, ease: 'expo.out'}, s.start + 1.7);
  tl.set(q('.items-note'), {y: 16}, 0);

  // 清单面板与收纳箱升起；面板透明度先走完（切点不留空场），位移继续缓落
  tl.set(q('.items-board'), {y: 70, rotate: -3.2}, 0);
  tl.to(q('.items-board'), {opacity: 1, duration: .45, ease: 'power2.out'}, s.start - .05);
  tl.to(q('.items-board'), {y: 0, rotate: -1.4, duration: 1.0, ease: 'expo.out'}, s.start + .05);
  tl.fromTo(qa('.storage-boxes .container-shape'), {opacity: 0, y: 60}, {opacity: .55, y: 0, stagger: .12, duration: .9, ease: 'expo.out'}, s.start + .45);
  tl.to(qa('.item-row'), {opacity: 1, x: 0, stagger: .06, duration: .4, ease: 'expo.out'}, s.start + .1);

  // 搬家模式开关拨到开
  tl.fromTo(q('.moving-mode .neu-switch'), {backgroundColor: '#dfe5e4'}, {backgroundColor: '#009688', duration: .5, ease: 'power2.out'}, s.start + .8);
  tl.fromTo(q('.moving-mode .neu-switch span'), {x: -36}, {x: 0, duration: .45, ease: 'back.out(1.8)'}, s.start + .8);

  // 两句话说进清单，各落进对应的箱子
  tl.set(q('.row-1'), {backgroundColor: 'rgba(0,150,136,0)'}, 0);
  tl.set(q('.row-2'), {backgroundColor: 'rgba(0,150,136,0)'}, 0);
  tl.to(q('.row-1'), {backgroundColor: 'rgba(0,150,136,.16)', duration: .3, ease: 'power2.in'}, s.start + 3.1);
  tl.to(q('.row-1'), {backgroundColor: 'rgba(0,150,136,0)', duration: .8, ease: 'power2.out'}, s.start + 3.4);
  tl.to(q('.row-2'), {backgroundColor: 'rgba(0,150,136,.16)', duration: .3, ease: 'power2.in'}, s.start + 4.3);
  tl.to(q('.row-2'), {backgroundColor: 'rgba(0,150,136,0)', duration: .8, ease: 'power2.out'}, s.start + 4.6);

  tl.fromTo(q('.fc-1'), {opacity: 0, x: 0, y: 0, scale: 1}, {opacity: 1, duration: .2}, s.start + 3.1);
  tl.to(q('.fc-1'), {x: 450, y: 560, scale: .5, opacity: 0, duration: .75, ease: 'power2.in'}, s.start + 3.3);
  tl.fromTo(q('.fc-2'), {opacity: 0, x: 0, y: 0, scale: 1}, {opacity: 1, duration: .2}, s.start + 4.3);
  tl.to(q('.fc-2'), {x: 190, y: 540, scale: .5, opacity: 0, duration: .75, ease: 'power2.in'}, s.start + 4.5);

  // 问一句，答案翻出来
  tl.to(q('.query-bar'), {opacity: 1, y: 0, duration: .5, ease: 'expo.out'}, s.start + 4.9);
  tl.set(q('.query-bar'), {y: 88}, 0);
  tl.fromTo(q('.query-mic'), {scale: 1}, {scale: 1.12, duration: .35, yoyo: true, repeat: 3, ease: 'sine.inOut'}, s.start + 5.1);
  tl.fromTo(q('.answer-card'), {opacity: 0, y: 26, scale: .92}, {opacity: 1, y: 0, scale: 1, duration: .6, ease: 'back.out(1.6)'}, s.start + 6.7);
  tl.to(q('.answer-check'), {scale: 1.2, duration: .3, yoyo: true, repeat: 1, ease: 'power2.out'}, s.start + 7.2);
  tl.to(q('.handsfree-tag'), {opacity: 1, y: 0, duration: .55, ease: 'expo.out'}, s.start + 8.0);
  tl.set(q('.handsfree-tag'), {y: 20}, 0);
};
