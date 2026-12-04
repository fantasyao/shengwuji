import React from 'react';
import {Split, reveal} from '../kit/text.jsx';
import {shot} from '../engine.js';
import {NoteCard, MdFileChip, VaultFolder, VaultGraph} from '../ui/VaultBoard.jsx';

// 笔记库：Markdown 卡立起 → 折成文件飞进归档夹 → 文件夹里的笔记连成图。
export function ObsidianView() {
  return <div className="clip-layer">
    <div className="stage stage-warm">
      <div className="aurora aurora-warm" />
      <div className="grain" />
      <div className="vignette" />
    </div>

    <div className="copy copy-obsidian">
      <div className="kicker">Markdown · 本地文件夹</div>
      <div className="headline-en"><Split text="Into your vault." by="word" lang="en" /></div>
      <h1 className="headline-zh"><Split text={'写完，就在\n你的笔记库里'} by="line" lang="zh-CN" /></h1>
      <div className="lead">导出 Markdown，录音和图片一起带上；<br />绑定文件夹，直接写进 Obsidian。</div>
      <div className="obsidian-note">归档、删除也有去处，清空夹子就清空历史。</div>
    </div>

    <NoteCard />
    <MdFileChip />
    <VaultGraph />
    <VaultFolder />
  </div>;
}

export const buildObsidian = () => tl => {
  const s = shot('obsidian');
  const sec = document.querySelector('section[data-shot="obsidian"]');
  const q = sel => document.querySelector(`section[data-shot="obsidian"] ${sel}`);
  const qa = sel => [...document.querySelectorAll(`section[data-shot="obsidian"] ${sel}`)];

  // 硬切（DIRECTION「其余硬切」）：不做光圈——深海底→暖纸面用椭圆张开，
  // 边缘会退化成一块奶油色圆斑盖在手机上（42.5s 实测三版都不行），光圈只留 12.5s
  tl.set(sec, {opacity: 0}, 0);
  tl.set(sec, {opacity: 1}, s.start);

  tl.set([q('.kicker'), q('.lead'), q('.obsidian-note')], {opacity: 0}, 0);
  // 正文逐行淡入：整块淡入会先留 0.8s 空白卡面，硬 clip 擦出又会把行字拦腰切断
  tl.set(qa('.note-md .md-line'), {opacity: 0}, 0);
  tl.set(q('.note-attachments'), {opacity: 0}, 0);
  tl.set(q('.md-file-chip'), {opacity: 0}, 0);
  tl.set(q('.vault-folder'), {opacity: 0}, 0);
  tl.set(q('.vault-graph'), {opacity: 0}, 0);
  tl.set(qa('.note-node'), {opacity: 0, scale: .7}, 0);
  tl.set(qa('.graph-line'), {scaleX: 0}, 0);

  // 硬切落在动作中：文案与正文在 s.start 之前就开动，切进来时画面已经是「正在写」，
  // 不是一整帧空纸面（42.5 实测：全部从 +0 起，切进去先空 0.4s）
  // 提前量按「末单元起点 + 时长」倒推算死：文案必须整段在切点前收住，
  // 否则切点那帧留着 blur(12px) 重影（实测 -0.75 起时「笔记库里」半透明发虚，成片抽帧可见）
  tl.fromTo(q('.kicker'), {opacity: 0, x: -14}, {opacity: 1, x: 0, duration: .55, ease: 'expo.out'}, s.start - .7);
  reveal(tl, q('.headline-en'), s.start - 1.05, {stagger: .06});
  reveal(tl, q('.headline-zh'), s.start - 1.15, {stagger: .18, dur: .85});
  tl.to(q('.lead'), {opacity: 1, y: 0, duration: .7, ease: 'expo.out'}, s.start + .9);
  tl.set(q('.lead'), {y: 18}, 0);
  tl.to(q('.obsidian-note'), {opacity: 1, y: 0, duration: .6, ease: 'expo.out'}, s.start + 1.2);
  tl.set(q('.obsidian-note'), {y: 14}, 0);

  // 卡片从右缘滑进来落定；正文同样从切点前开写——从 +0.12 起时前 4 帧是空卡面
  tl.set(q('.note-card'), {opacity: 1, x: 260, y: 18, rotate: 1.4}, 0);
  tl.to(q('.note-card'), {x: 0, y: 0, rotate: 0, duration: .8, ease: 'expo.out'}, s.start - .12);
  tl.to(qa('.note-md .md-line'), {opacity: 1, stagger: .085, duration: .22, ease: 'none'}, s.start - .62);
  tl.fromTo(q('.note-caret'), {opacity: 0}, {opacity: .9, duration: .3, yoyo: true, repeat: 5, ease: 'none'}, s.start + 1.15);
  tl.to(q('.note-attachments'), {opacity: 1, y: 0, duration: .55, ease: 'expo.out'}, s.start + 1.75);
  tl.set(q('.note-attachments'), {y: 12}, 0);

  // 折成 md 文件，飞进归档夹
  tl.to(q('.note-card'), {scaleY: .06, y: 330, opacity: 0, duration: .6, ease: 'power3.in'}, s.start + 4.3);
  tl.fromTo(q('.md-file-chip'), {opacity: 0, y: 26, scale: .9}, {opacity: 1, y: 0, scale: 1, duration: .5, ease: 'back.out(1.5)'}, s.start + 4.55);
  tl.fromTo(q('.vault-folder'), {opacity: 0, y: 56}, {opacity: 1, y: 0, duration: .8, ease: 'expo.out'}, s.start + 4.6);
  tl.to(q('.md-file-chip'), {x: 240, y: 160, scale: .55, opacity: 0, duration: .8, ease: 'power2.in'}, s.start + 5.3);

  // 归档夹里的笔记节点连成图
  tl.to(q('.vault-graph'), {opacity: 1, duration: .5}, s.start + 5.6);
  tl.to(qa('.note-node'), {opacity: 1, scale: 1, stagger: .16, duration: .55, ease: 'back.out(1.8)'}, s.start + 6.7);
  tl.to(qa('.graph-line'), {scaleX: 1, stagger: .12, duration: .5, ease: 'power2.out'}, s.start + 7.0);
  tl.fromTo(q('.folder-file.f1'), {backgroundColor: 'rgba(255,253,246,.7)'}, {backgroundColor: 'rgba(255,253,246,1)', duration: .5, yoyo: true, repeat: 1, ease: 'power2.out'}, s.start + 7.0);
};
