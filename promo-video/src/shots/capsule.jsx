import React from 'react';
import {Split, reveal} from '../kit/text.jsx';
import {shot} from '../engine.js';
import {CapsuleHandle, OverlayPanel, CalendarToast, VolumeKey} from '../ui/OverlayPanel.jsx';
import {Phone, BrowserPage} from '../ui/Phone.jsx';
import {Icon} from '../ui/icons.jsx';

// 悬浮窗：胶囊形状的遮罩推开阅读页，长按音量键，面板从屏幕右缘滑出。
export function CapsuleView() {
  return <div className="clip-layer">
    <div className="stage stage-navy">
      <div className="aurora aurora-teal" />
      <div className="aurora aurora-blue" />
      <div className="grain" />
      <div className="vignette" />
    </div>

    <div className="copy copy-capsule">
      <div className="kicker">悬浮窗 · 任何界面</div>
      <div className="headline-en"><Split text="Any screen. Just speak." by="word" lang="en" /></div>
      <h1 className="headline-zh"><Split text={'任何界面，\n按住说一句'} by="line" lang="zh-CN" /></h1>
      <div className="lead">长按音量键呼出悬浮窗，说完即走；<br />说出的时间，一键写进日历。</div>
      <VolumeKey />
      <div className="capsule-tip"><Icon name="bolt" size={18} />胶囊常驻屏幕边缘，不打断手上的事</div>
    </div>

    <Phone width={300} height={650} scale={1.9} className="capsule-phone" style={{left: 1150, top: -6}}>
      <BrowserPage />
      <div className="capsule-mini-slot">
        <CapsuleHandle className="mini-capsule" style={{transform: 'scale(.25)', transformOrigin: 'top left'}} />
      </div>
      <OverlayPanel className="capsule-panel" />
    </Phone>

    <CalendarToast className="capsule-toast" />
  </div>;
}

export const buildCapsule = () => tl => {
  const s = shot('capsule');
  const sec = document.querySelector('section[data-shot="capsule"]');
  const q = sel => document.querySelector(`section[data-shot="capsule"] ${sel}`);
  const qa = sel => [...document.querySelectorAll(`section[data-shot="capsule"] ${sel}`)];

  tl.fromTo(sec, {opacity: 0}, {opacity: 1, duration: .35, ease: 'none'}, s.start - .25);
  // 全片唯一一处光圈遮罩：深海底→深海底，边缘看不出来；换暖纸面就会露成圆斑
  tl.set(q('.clip-layer'), {clipPath: 'ellipse(48px 160px at 50% 42%)'}, 0);
  tl.to(q('.clip-layer'), {clipPath: 'ellipse(1400px 950px at 50% 46%)', duration: .9, ease: 'expo.inOut'}, s.start);

  tl.set([q('.kicker'), q('.lead'), q('.capsule-tip'), q('.volume-key-wrap')], {opacity: 0}, 0);

  tl.fromTo(q('.kicker'), {opacity: 0, x: -14}, {opacity: 1, x: 0, duration: .55, ease: 'expo.out'}, s.start + .45);
  reveal(tl, q('.headline-en'), s.start + .7, {stagger: .06});
  reveal(tl, q('.headline-zh'), s.start + .95, {stagger: .18, dur: .85});
  tl.to(q('.lead'), {opacity: 1, y: 0, duration: .7, ease: 'expo.out'}, s.start + 1.55);
  tl.set(q('.lead'), {y: 18}, 0);
  tl.to(q('.volume-key-wrap'), {opacity: 1, y: 0, duration: .65, ease: 'expo.out'}, s.start + 2.0);
  tl.set(q('.volume-key-wrap'), {y: 20}, 0);
  tl.to(q('.capsule-tip'), {opacity: 1, y: 0, duration: .6, ease: 'expo.out'}, s.start + 2.3);
  tl.set(q('.capsule-tip'), {y: 16}, 0);

  // 面板滑出前，屏幕先压暗；胶囊把手轻微回弹
  tl.set(q('.screen-scrim'), {opacity: 0}, 0);
  // 压暗要压到位：面板是半透明的，正文从卡片缝里透出来会跟卡片抢读（0.58 时字仍清晰）
  tl.to(q('.screen-scrim'), {opacity: .74, duration: .6, ease: 'power2.out'}, s.start + 1.5);
  // 只压暗不够：正文依旧能读，和卡片形成虚实重影；阅读页正文同步失焦+褪色
  tl.set(q('.browser-article'), {filter: 'blur(0px)', opacity: 1}, 0);
  tl.to(q('.browser-article'), {filter: 'blur(4px)', opacity: .6, duration: .6, ease: 'power2.out'}, s.start + 1.5);
  tl.set(q('.capsule-panel'), {x: 320}, 0);
  tl.to(q('.capsule-panel'), {x: 0, duration: .9, ease: 'expo.out'}, s.start + 1.5);
  tl.to(q('.capsule-mini-slot'), {scaleX: 1.08, duration: .5, ease: 'power2.out'}, s.start + 1.5);

  // 面板头部与折叠卡片依次就位
  tl.set(q('.ov-header'), {opacity: 0}, 0);
  tl.set(qa('.ov-card-collapsed'), {opacity: 0, x: 26}, 0);
  tl.to(q('.ov-header'), {opacity: 1, duration: .4}, s.start + 1.75);
  tl.to(qa('.ov-card-collapsed'), {opacity: 1, x: 0, stagger: .08, duration: .45, ease: 'expo.out'}, s.start + 1.9);

  // 第一张卡片展开，时间短语高亮
  tl.set(q('.ov-card-expanded'), {opacity: 0, scale: .93}, 0);
  tl.to(q('.ov-card-expanded'), {opacity: 1, scale: 1, duration: .55, ease: 'back.out(1.6)'}, s.start + 3.3);
  tl.fromTo(q('.ov-time-pill'), {scale: 1}, {scale: 1.12, duration: .3, ease: 'power2.out'}, s.start + 4.0);
  tl.to(q('.ov-time-pill'), {scale: 1, duration: .45, ease: 'power2.inOut'}, s.start + 4.35);

  // 点闹钟 → 系统日历确认条
  tl.set(q('.capsule-toast'), {opacity: 0, y: 34, scale: .94}, 0);
  tl.to(q('.capsule-toast'), {opacity: 1, y: 0, scale: 1, duration: .65, ease: 'back.out(1.5)'}, s.start + 6.5);
  tl.to(q('.toast-check'), {scale: 1.15, duration: .3, yoyo: true, repeat: 1, ease: 'power2.out'}, s.start + 7.0);
  tl.to(q('.ov-card-expanded'), {y: -3, duration: 1.2, ease: 'sine.inOut'}, s.start + 7.4);
};
