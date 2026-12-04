import React from 'react';
import {Split, reveal} from '../kit/text.jsx';
import {shot} from '../engine.js';
import {OfflinePhone, CloudOff, AirplaneTile, DataRing} from '../ui/OfflinePhone.jsx';

// 离线：白闪之后是手机剖面。模型在机身里，云被划掉。
export function OfflineView() {
  return <>
    <div className="stage stage-navy">
      <div className="aurora aurora-teal" />
      <div className="aurora aurora-blue" />
      <div className="grain" />
      <div className="vignette" />
    </div>

    <div className="copy copy-offline">
      <div className="kicker">完全离线 · SenseVoice</div>
      <div className="headline-en"><Split text="On-device. No cloud." by="word" lang="en" /></div>
      <h1 className="headline-zh"><Split text={'识别在\n手机里完成'} by="line" lang="zh-CN" /></h1>
      <div className="lead">模型内置在 APK 里，飞行模式也能识别；<br />录音和文字，都不上传。</div>
      <AirplaneTile />
      <div className="offline-note">从安装那一刻起，就不需要网络。</div>
    </div>

    <DataRing />
    <OfflinePhone />
    <CloudOff className="offline-cloud" />
    <div className="white-flash" />
  </>;
}

export const buildOffline = () => tl => {
  const s = shot('offline');
  const sec = document.querySelector('section[data-shot="offline"]');
  const q = sel => document.querySelector(`section[data-shot="offline"] ${sel}`);
  const qa = sel => [...document.querySelectorAll(`section[data-shot="offline"] ${sel}`)];

  tl.fromTo(sec, {opacity: 0}, {opacity: 1, duration: .35, ease: 'none'}, s.start - .2);
  tl.set(q('.white-flash'), {opacity: 1}, 0);
  tl.to(q('.white-flash'), {opacity: 0, duration: .35, ease: 'power2.out'}, s.start);

  tl.set([q('.kicker'), q('.lead'), q('.offline-note')], {opacity: 0}, 0);
  tl.set(qa('.offline-device-wrap'), {opacity: 0}, 0);
  tl.set(q('.data-ring'), {opacity: 0}, 0);
  tl.set(q('.offline-cloud'), {opacity: 0}, 0);
  tl.set(q('.airplane-tile'), {opacity: 0}, 0);
  tl.set(q('.local-badge'), {opacity: 0}, 0);

  tl.fromTo(q('.kicker'), {opacity: 0, x: -14}, {opacity: 1, x: 0, duration: .55, ease: 'expo.out'}, s.start + .45);
  reveal(tl, q('.headline-en'), s.start + .7, {stagger: .06});
  reveal(tl, q('.headline-zh'), s.start + .95, {stagger: .18, dur: .85});
  tl.to(q('.lead'), {opacity: 1, y: 0, duration: .7, ease: 'expo.out'}, s.start + 1.55);
  tl.set(q('.lead'), {y: 18}, 0);
  tl.to(q('.airplane-tile'), {opacity: 1, y: 0, duration: .6, ease: 'expo.out'}, s.start + 2.0);
  tl.set(q('.airplane-tile'), {y: 18}, 0);
  tl.to(q('.offline-note'), {opacity: 1, y: 0, duration: .6, ease: 'expo.out'}, s.start + 2.3);
  tl.set(q('.offline-note'), {y: 14}, 0);

  // 手机剖面入画：白闪一散就在场（原本 +0.5s 才起，切点后有半秒空画面）
  tl.fromTo(q('.offline-device-wrap'), {opacity: 0, y: 60}, {opacity: 1, y: 0, duration: .95, ease: 'expo.out'}, s.start + .05);
  tl.fromTo(q('.data-ring'), {opacity: 0, scale: .9}, {opacity: 1, scale: 1, duration: 1.2, ease: 'expo.out'}, s.start + .8);
  tl.fromTo(q('.offline-cloud'), {opacity: 0, y: -20}, {opacity: 1, y: 0, duration: .7, ease: 'expo.out'}, s.start + 2.0);

  // 飞行模式打开
  tl.fromTo(q('.airplane-tile .neu-switch'), {backgroundColor: 'rgba(255,255,255,.22)'}, {backgroundColor: '#009688', duration: .5, ease: 'power2.out'}, s.start + 1.2);
  tl.fromTo(q('.airplane-tile .neu-switch span'), {x: -36}, {x: 0, duration: .45, ease: 'back.out(1.8)'}, s.start + 1.2);

  // 芯片亮起，声波流入
  tl.set(q('.sense-chip'), {opacity: .35}, 0);
  tl.to(q('.sense-chip'), {opacity: 1, duration: .5, ease: 'power2.out'}, s.start + 3.0);
  tl.fromTo(q('.chip-glow'), {opacity: 0, scale: .65}, {opacity: 1, scale: 1.15, duration: .8, ease: 'expo.out'}, s.start + 3.0);
  tl.to(q('.chip-glow'), {opacity: .45, scale: 1, duration: 1.0, ease: 'sine.inOut'}, s.start + 3.8);
  tl.fromTo(qa('.rec-wave .wave-bar'), {scaleY: .3}, {scaleY: 1, duration: .5, stagger: .03, ease: 'power2.out'}, s.start + 3.0);
  tl.fromTo(q('.offline-ring.ring-1'), {scale: .92, opacity: .3}, {scale: 1.02, opacity: .8, duration: 1.4, ease: 'sine.out'}, s.start + 3.0);
  tl.fromTo(q('.offline-ring.ring-2'), {scale: .94, opacity: .2}, {scale: 1.03, opacity: .6, duration: 1.6, ease: 'sine.out'}, s.start + 3.15);

  // 数据留在本机：环闭合、云划掉、本机徽标落位
  tl.fromTo(q('.data-ring'), {borderColor: 'rgba(0,150,136,.5)'}, {borderColor: 'rgba(126,244,224,.82)', duration: .9, ease: 'power2.out'}, s.start + 5.3);
  tl.fromTo(q('.cloud-strike'), {scaleX: 0}, {scaleX: 1, duration: .5, ease: 'power3.out'}, s.start + 5.3);
  tl.to(q('.cloud-icon'), {opacity: .35, duration: .5}, s.start + 5.5);
  tl.to(q('.local-badge'), {opacity: 1, y: 0, duration: .55, ease: 'expo.out'}, s.start + 5.5);
  tl.set(q('.local-badge'), {y: 14}, 0);
  tl.to(q('.rec-result'), {boxShadow: '0 0 0 1px rgba(126,244,224,.5)', duration: .6}, s.start + 5.6);

  // 后半段不留死画面：镜头持续缓推 + 芯片呼吸 + 波形轻摆（check_delivery 提示此处曾有 8.3s 近静止）
  tl.to(q('.offline-device-wrap'), {scale: 1.03, duration: 8.2, ease: 'sine.inOut'}, s.start + 1.5);
  tl.to(qa('.rec-wave .wave-bar'), {scaleY: .6, duration: .42, stagger: {each: .02, yoyo: true, repeat: 9}, ease: 'sine.inOut'}, s.start + 4.2);
  tl.to(q('.chip-glow'), {opacity: .8, scale: 1.12, duration: 1.5, yoyo: true, repeat: 6, ease: 'sine.inOut'}, s.start + 4.9);
};
