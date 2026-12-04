import React from 'react';
import {Icon} from './icons.jsx';
import {Waveform, Container} from './atoms.jsx';
import {StatusBar} from './Phone.jsx';

const ITEMS = [
  {name: '洗发露', place: '3 号箱子', box: '3', tone: 'teal'},
  {name: '牙刷', place: '厨房小推车', box: '2', tone: 'orange'},
  {name: '插线板', place: '书桌第二个抽屉', box: '1', tone: 'teal'},
  {name: '冬被', place: '床底收纳箱', box: '2', tone: 'orange'},
  {name: '电风扇', place: '桌上', box: '1', tone: 'teal'},
];

export function StorageBoxes() {
  return (
    <div className="storage-boxes">
      <Container label="1 号箱" sub="书桌 / 电风扇" className="box-1" tone="teal" />
      <Container label="2 号箱" sub="厨房 / 冬被" className="box-2" tone="orange" />
      <Container label="3 号箱" sub="洗护 / 洗发露" className="box-3" tone="teal" />
    </div>
  );
}

export function ItemsBoard() {
  return (
    <div className="items-board">
      <StatusBar time="14:30" />
      <div className="items-head">
        <div>
          <div className="items-kicker">声物记 · 查物品</div>
          <div className="items-title">物品 <span>18 件</span></div>
        </div>
        <div className="items-head-actions">
          <span className="round-btn"><Icon name="search" size={22} /></span>
          <span className="round-btn"><Icon name="filter" size={22} /></span>
        </div>
      </div>

      <div className="moving-mode">
        <span className="moving-icon"><Icon name="inventory" size={22} /></span>
        <div className="moving-copy">
          <strong>搬家模式</strong>
          <span>持续录音 · 说一句记一条</span>
        </div>
        <div className="neu-switch on"><span /></div>
      </div>

      <div className="items-list">
        {ITEMS.map((it, i) => (
          <div className={'item-row row-' + (i + 1)} key={it.name}>
            <span className={'item-box-icon ' + it.tone}><Icon name="inventory" size={22} /></span>
            <span className="item-name">{it.name}</span>
            <span className="item-dots" />
            <span className={'item-pin ' + it.tone}><Icon name="place" size={21} /></span>
            <span className="item-place">{it.place}</span>
          </div>
        ))}
      </div>

      <QueryBar />
      <AnswerCard />
    </div>
  );
}

export function QueryBar() {
  return (
    <div className="query-bar">
      <span className="query-mic"><Icon name="mic" size={24} /></span>
      <span className="query-text">电风扇在哪</span>
      <Waveform height={26} width={3} gap={4} color="rgba(255,255,255,.85)" />
      <span className="query-listening">正在听</span>
    </div>
  );
}

export function AnswerCard() {
  return (
    <div className="answer-card">
      <span className="answer-icon"><Icon name="inventory" size={28} /></span>
      <div className="answer-copy">
        <span className="answer-label">电风扇</span>
        <span className="answer-place">在 桌上</span>
      </div>
      <span className="answer-check"><Icon name="check" size={20} /></span>
    </div>
  );
}

export function HandsfreeTag() {
  return (
    <div className="handsfree-tag">
      <Icon name="wave" size={22} />
      双手不用碰手机
    </div>
  );
}

export function SavedChip({text, className = ''}) {
  return (
    <div className={'saved-chip ' + className}>
      <span className="saved-check"><Icon name="check" size={14} /></span>
      {text}
    </div>
  );
}
